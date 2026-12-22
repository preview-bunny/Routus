import hmac
import json
import secrets
import unittest
from datetime import timedelta
from unittest.mock import patch

from backend import lambda_function as api
from backend.tests.test_activity_candidates import NOW, request, venue
from backend.tests.test_activity_ranking import evaluated


KEY_NAME = "RECOMMENDATION_DETAIL_SIGNING_KEY"


class ContextTests(unittest.TestCase):
    def setUp(self):
        self.key = secrets.token_hex(32)
        env = patch.dict("os.environ", {KEY_NAME: self.key})
        env.start()
        self.addCleanup(env.stop)

    def result(self, choices=None, rain=False, **preferences):
        search, candidates = evaluated([venue("a", price=0), venue("b")], **preferences)
        return api.ranked_activity_result(search, candidates, choices or {}, rain, NOW)

    def test_handler_signs_only_final_choices_and_omits_original_data(self):
        body = request(
            includedPlaceIDs=["a", "b", "extra", "not-returned"], excludedPlaceIDs=["hidden"],
            activityTypes=["rest"], preferredActivityTypes=["walk", "food"], preferIndoor=True,
        )
        body["filters"] = {"maxDistanceMeters": 500, "maxBudgetKRWPerPerson": 8000}
        choices = {"b": ("b:rest:0", "목록 이유"), "a": ("a:rest:0", "두 번째")}
        places = [
            venue("a", price=0), venue("b", privateHistory="private"),
            venue("extra"), venue("not-returned", price=8001),
        ]
        with patch.dict("os.environ", {"KAKAO_REST_API_KEY": "test"}), patch.object(
            api, "datetime", wraps=type(NOW)
        ) as clock, patch.object(api, "load_place_data", return_value=(places, [])), patch.object(
            api, "get_rain_status", return_value=True
        ), patch.object(api, "request_activity_ranking", return_value=choices), patch.object(
            api, "log_recommendation"
        ) as log:
            clock.now.return_value = NOW
            response = api.lambda_handler({"body": json.dumps(body)}, None)
        self.assertEqual(response["statusCode"], 200)
        result = json.loads(response["body"])
        context = result["detailContext"]
        text = context["summary"]
        self.assertEqual(context["signature"], hmac.new(
            self.key.encode(), text.encode(), "sha256"
        ).hexdigest())
        summary = json.loads(text)
        self.assertEqual(summary["requestedAt"], NOW.isoformat())
        self.assertEqual(summary["deadline"], (NOW + timedelta(minutes=30)).isoformat())
        self.assertEqual(summary["availableMinutes"], 30)
        self.assertEqual(summary["maxBudgetKRWPerPerson"], 8000)
        self.assertEqual(summary["maxDistanceMeters"], 500)
        self.assertTrue(summary["isRaining"] and summary["preferIndoor"])
        self.assertEqual(summary["preferredActivityTypes"], ["walk", "food"])
        self.assertEqual(summary["activityTypes"], ["rest"])
        self.assertEqual([c["placeID"] for c in summary["candidates"]], ["b", "a", "extra"])
        for candidate, place in zip(summary["candidates"], result["places"]):
            self.assertEqual(candidate["placeID"], place["id"])
            for field in ("rank", "activityID", "estimatedDurationSeconds", "estimatedCostKRWPerPerson",
                          "walkingDurationSeconds", "latestArrivalAt"):
                self.assertEqual(candidate[field], place["recommendation"][field])
        for field in ("latitude", "longitude", "hidden", "not-returned", "private", "목록 이유",
                      "includedPlaceIDs", "excludedPlaceIDs", "details", "address"):
            self.assertNotIn(field, text)
        for value in (text, context["signature"], self.key, summary["searchID"]):
            self.assertNotIn(value, str(log.call_args_list))

    def test_fallback_signs_ten_and_separates_repeated_searches(self):
        search, candidates = evaluated([venue(str(i)) for i in range(15)])
        first, second = [
            api.ranked_activity_result(search, candidates, {}, None, NOW) for _ in range(2)
        ]
        self.assertEqual(first["recommendationStatus"], "unavailable")
        summary = json.loads(first["detailContext"]["summary"])
        self.assertEqual(len(summary["candidates"]), 10)
        self.assertEqual([c["placeID"] for c in summary["candidates"]], [p["id"] for p in first["places"]])
        self.assertNotEqual(summary["searchID"], json.loads(second["detailContext"]["summary"])["searchID"])
        self.assertNotIn("isRaining", summary)
        self.assertNotIn("preferredActivityTypes", summary)
        self.assertIs(json.loads(self.result()["detailContext"]["summary"])["isRaining"], False)

    def test_missing_or_short_key_and_oversized_summary_preserve_list(self):
        for choices in ({}, {"a": ("a:rest:0", "추천")}):
            expected = self.result(choices)
            expected.pop("detailContext")
            for value in ("", " ", "short"):
                with patch.dict("os.environ", {KEY_NAME: value}):
                    self.assertEqual(self.result(choices), expected)
            with patch.object(api, "DETAIL_SUMMARY_MAX_BYTES", 1):
                self.assertEqual(self.result(choices), expected)

    def test_empty_result_and_expired_choices_are_not_signed(self):
        search, candidates = evaluated([venue("a", durations=(30,)), venue("b")])
        later = NOW + timedelta(seconds=1)
        result = api.ranked_activity_result(search, candidates, {"a": ("a:rest:0", "만료")}, None, later)
        self.assertEqual(result["recommendationStatus"], "unavailable")
        self.assertEqual([c["placeID"] for c in json.loads(result["detailContext"]["summary"])["candidates"]], ["b"])
        empty = api.ranked_activity_result(search, candidates, {}, None, search.deadline)
        self.assertEqual(empty, {"places": []})

    def detail(self, **preferences):
        return {
            "detailContext": self.result(**preferences)["detailContext"],
            "placeID": "a", "activityID": "a:rest:0", "hiddenPlaceIDs": [],
        }

    def test_reject_changed_text_signature_or_key_before_parsing(self):
        body = self.detail()
        context = body["detailContext"]
        for invalid in (
            None, [], {}, dict(context, summary=None), dict(context, signature="서명"),
            dict(context, summary=context["summary"] + " "),
            dict(context, summary=context["summary"].replace('"rank":1', '"rank":2')),
            dict(context, signature=self.detail()["detailContext"]["signature"]),
            dict(context, summary="x" * (api.DETAIL_SUMMARY_MAX_BYTES + 1)),
        ):
            with self.assertRaises(ValueError), patch.object(api.json, "loads") as parse:
                api.verify_detail_request(dict(body, detailContext=invalid), NOW)
            parse.assert_not_called()
        with patch.dict("os.environ", {KEY_NAME: secrets.token_hex(32)}), self.assertRaises(ValueError):
            api.verify_detail_request(body, NOW)
        with patch.dict("os.environ", {KEY_NAME: ""}), self.assertRaises(api.DetailUnavailable):
            api.verify_detail_request(body, NOW)

    def test_reject_cross_place_hidden_and_untrusted_fields(self):
        body = self.detail()
        for changes in (
            {"placeID": "unknown"}, {"activityID": "b:rest:0"}, {"activityID": "a:rest:1"},
            {"placeID": []}, {"hiddenPlaceIDs": ["a"]}, {"hiddenPlaceIDs": ["unknown"]},
            {"hiddenPlaceIDs": "b"}, {"hiddenPlaceIDs": [[]]}, {"allowPersonalization": 1},
            {"preferredActivityTypes": ["walk"]}, {"isRaining": True}, {"deadline": "later"},
        ):
            with self.subTest(changes=changes), self.assertRaises(ValueError):
                api.verify_detail_request(dict(body, **changes), NOW)

    def test_consent_can_only_narrow_original_preference_and_weather_is_reused(self):
        body = self.detail(preferredActivityTypes=["walk"], activityTypes=["rest"], rain=None)
        with patch.object(api, "urlopen") as send, patch.object(api, "load_place_data") as load:
            for consent in ({}, {"allowPersonalization": False}, {"allowPersonalization": True}):
                data = api.verify_detail_request(dict(body, **consent), NOW)
                self.assertEqual(data["activityTypes"], ["rest"])
                self.assertNotIn("isRaining", data)
                self.assertEqual(data.get("preferredActivityTypes"), ["walk"] if any(consent.values()) else None)
                self.assertEqual(data["selected"]["placeID"], "a")
                self.assertEqual([item["placeID"] for item in data["candidates"]], ["b"])
            send.assert_not_called()
            load.assert_not_called()
        hidden = api.verify_detail_request(dict(self.detail(), hiddenPlaceIDs=["b"], allowPersonalization=True), NOW)
        self.assertNotIn("preferredActivityTypes", hidden)
        self.assertIs(hidden["isRaining"], False)
        self.assertEqual(hidden["candidates"], [])

    def test_walking_and_activity_deadline_exact_then_expired(self):
        search, candidates = evaluated([venue()])
        candidates[0].activities[0]["walkingDurationSeconds"] = 300
        result = api.ranked_activity_result(search, candidates, {}, True, NOW)
        body = dict(self.detail(), detailContext=result["detailContext"])
        exact = NOW + timedelta(minutes=5)
        self.assertTrue(api.verify_detail_request(body, exact)["isRaining"])
        for late in (exact + timedelta(seconds=1), search.deadline):
            with self.assertRaises(api.DetailExpired):
                api.verify_detail_request(body, late)

    def test_expiring_comparison_keeps_selected_and_remaining_original_ranks(self):
        event = {
            "title": "체험", "placeID": "b", "startsOn": "2026-12-22", "endsOn": "2026-12-22",
            "dailyHours": {"opensAt": "14:00", "closesAt": "15:00", "lastEntryAt": "14:02"},
        }
        search = api.parse_activity_search(request(), NOW)
        places = [venue("a"), venue("b", hoursSource="eventSchedule"), venue("c"), venue("d")]
        matches = api.activity_candidates(search, places, [event])
        candidates = api.evaluate_activity_candidates(search, matches, "test").candidates
        choices = {key: (key + ":rest:0", "추천") for key in "abcd"}
        result = api.ranked_activity_result(search, candidates, choices, False, NOW)
        body = dict(self.detail(), detailContext=result["detailContext"], hiddenPlaceIDs=["c"])
        exact = NOW + timedelta(minutes=2)
        before = api.verify_detail_request(body, exact)
        self.assertEqual([item["rank"] for item in before["candidates"]], [2, 4])
        self.assertEqual(before["candidates"][0]["eventTitle"], "체험")
        later = exact + timedelta(seconds=1)
        after = api.verify_detail_request(body, later)
        self.assertEqual(after["selected"], before["selected"])
        self.assertEqual([item["rank"] for item in after["candidates"]], [4])
        selected = dict(body, placeID="b", activityID="b:rest:0")
        with self.assertRaises(api.DetailExpired):
            api.verify_detail_request(selected, later)

    def test_invalid_summary_format_is_not_treated_as_a_valid_choice(self):
        body = self.detail()
        summary = json.loads(body["detailContext"]["summary"])
        for change in (
            {"version": 2}, {"deadline": None}, {"deadline": "2026-12-22T14:30:00"},
            {"candidates": []}, {"candidates": [None]}, {"candidates": summary["candidates"] * 6},
        ):
            text = json.dumps(dict(summary, **change))
            signature = hmac.new(self.key.encode(), text.encode(), "sha256").hexdigest()
            context = {"summary": text, "signature": signature}
            with self.assertRaises(ValueError):
                api.verify_detail_request(dict(body, detailContext=context), NOW)

    def test_legacy_searches_do_not_issue_detail_context(self):
        with patch.object(api, "load_place_data", return_value=([venue()], [])), patch.object(
            api, "get_rain_status", return_value=None
        ), patch.object(api, "request_recommendations", side_effect=api.GeminiUnavailableAfterRetry()), patch.object(
            api, "log_recommendation"
        ), patch.object(api, "datetime", wraps=type(NOW)) as clock:
            clock.now.return_value = NOW
            for mode in ("keyword", "nearby", "conditions"):
                body = {"mode": mode, "center": request()["center"]}
                if mode == "keyword":
                    body["keyword"] = "카페"
                response = api.lambda_handler({"body": json.dumps(body)}, None)
                self.assertEqual(response["statusCode"], 200)
                result = json.loads(response["body"])
                self.assertEqual(len(result["places"]), 1)
                self.assertNotIn("detailContext", result)
