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
            includedPlaceIDs=["a", "b", "not-returned"], excludedPlaceIDs=["hidden"],
            activityTypes=["rest"], preferredActivityTypes=["walk", "food"], preferIndoor=True,
        )
        body["filters"] = {"maxDistanceMeters": 500, "maxBudgetKRWPerPerson": 8000}
        choices = {"b": ("b:rest:0", "목록 이유"), "a": ("a:rest:0", "두 번째")}
        places = [venue("a", price=0), venue("b", privateHistory="private"), venue("not-returned")]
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
        self.assertEqual([c["placeID"] for c in summary["candidates"]], ["b", "a"])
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
