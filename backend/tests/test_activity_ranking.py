import io
import json
import unittest
from contextlib import ExitStack
from datetime import datetime, timedelta
from pathlib import Path
from urllib.error import HTTPError
from unittest.mock import patch

from backend import lambda_function as api
from backend.tests.test_activity_candidates import NOW, request, venue


def selection(key, index=0, reason="잠깐 쉬어갈 수 있어요."):
    return {"placeID": key, "activityID": f"{key}:rest:{index}", "reason": reason}


def payload(entries):
    text = json.dumps({"recommendations": entries})
    return {"candidates": [{"finishReason": "STOP", "content": {"parts": [{"text": text}]}}]}


def evaluated(places, **preferences):
    search = api.parse_activity_search(request(**preferences), NOW)
    matches = api.activity_candidates(search, places, [])
    result = api.evaluate_activity_candidates(search, matches, "test")
    return search, result.candidates


class RankingTests(unittest.TestCase):
    def test_valid_pairs_keep_first_valid_choice_and_model_order(self):
        _, candidates = evaluated([venue("a", durations=(10, 15)), venue("b"), venue("c")])
        entries = [
            None, {}, selection("a", reason=" "), selection("missing"),
            dict(selection("a"), activityID="b:rest:0"), dict(selection("a"), placeID=[]),
            selection("b"), selection("a", 1, "  함께 쉬어요. "), selection("a"),
        ]
        choices = api.valid_activity_choices(entries, candidates)
        self.assertEqual(list(choices), ["b", "a"])
        self.assertEqual(choices["a"], ("a:rest:1", "함께 쉬어요."))

    def test_limit_and_partial_responses(self):
        with patch.object(api, "WALKING_CANDIDATE_TARGET", 20):
            _, candidates = evaluated([venue(str(i)) for i in range(20)])
        for count in (0, 1, 3, 4, 10, 20):
            entries = [selection(str(i)) for i in range(count)]
            choices = api.valid_activity_choices(entries, candidates)
            self.assertEqual(list(choices), [str(i) for i in range(min(count, 10))])

    def test_gemini_input_and_response_schema(self):
        search, candidates = evaluated(
            [venue(price=0, durations=(15, 20))], activityTypes=["rest"],
            preferIndoor=True, preferredActivityTypes=["food"],
        )
        response = io.StringIO(json.dumps(payload([selection("a", 1)])))
        response.status = 200
        with patch.dict("os.environ", {"GEMINI_API_KEY": "test"}), patch.object(
            api, "urlopen", return_value=response
        ) as send, patch.object(api, "log_recommendation"):
            choices = api.request_activity_ranking(search, candidates, True, None)
        self.assertEqual(choices["a"][0], "a:rest:1")
        body = json.loads(send.call_args.args[0].data)
        config = body["generationConfig"]
        self.assertEqual(config["maxOutputTokens"], 4096)
        schema = config["responseJsonSchema"]["properties"]["recommendations"]["items"]
        self.assertEqual(schema["required"], ["placeID", "activityID", "reason"])
        data = json.loads(body["contents"][0]["parts"][0]["text"])
        self.assertEqual(data["preferredActivityTypes"], ["food"])
        self.assertEqual(data["activityTypes"], ["rest"])
        self.assertTrue(data["preferIndoor"] and data["isRaining"])
        item = data["candidates"][0]
        self.assertEqual(len(item["activities"]), 2)
        self.assertEqual(item["priceKRWPerPerson"], 0)
        self.assertNotIn("latitude", item)
        self.assertNotIn("longitude", item)
        self.assertNotIn("details", item)

    def test_missing_weather_and_no_consent_omit_fields(self):
        search, candidates = evaluated([venue()], preferIndoor=True)
        with patch.object(api, "generate_recommendations", return_value=payload([])) as send:
            api.request_activity_ranking(search, [], None, None)
            send.assert_not_called()
            api.request_activity_ranking(search, candidates, None, None)
        data = send.call_args.args[0]
        self.assertNotIn("isRaining", data)
        self.assertNotIn("preferredActivityTypes", data)
        self.assertTrue(data["preferIndoor"])


class FinalSelectionTests(unittest.TestCase):
    def test_preserves_surviving_choices_before_supplements_and_reassigns_ranks(self):
        search, matches = evaluated([venue("a", durations=(30,)), venue("b"), venue("c"), venue("d")])
        choices = api.valid_activity_choices([selection("a"), selection("d"), selection("b")], matches)
        result = api.ranked_activity_result(search, matches, choices, False, NOW + timedelta(seconds=1))
        self.assertEqual([p["id"] for p in result["places"]], ["d", "b", "c"])
        self.assertNotIn("recommendationStatus", result)
        for rank, place in enumerate(result["places"], 1):
            self.assertEqual(place["recommendation"]["rank"], rank)
            self.assertEqual(place["recommendation"]["calculatedAt"], "2026-12-22T14:00:01+09:00")
            self.assertNotIn("activities", place)
            self.assertNotIn("isMock", place)

    def test_supplement_stops_at_five_or_available_count(self):
        for available, selected, expected in ((2, 1, 2), (8, 1, 5), (8, 4, 5), (8, 5, 5), (8, 6, 6)):
            with self.subTest(available=available, selected=selected):
                keys = "abcdefgh"[:available]
                search, matches = evaluated([venue(k, durations=(10, 15)) for k in keys])
                order = keys[::-1][:selected]
                choices = api.valid_activity_choices([selection(k, 1) for k in order], matches)
                places = api.ranked_activity_result(search, matches, choices, False, NOW)["places"]
                ids = [p["id"] for p in places]
                self.assertEqual(ids[:selected], list(order))
                self.assertEqual(len(ids), expected)
                self.assertEqual(len(set(ids)), expected)

    def test_expired_choice_can_return_only_with_valid_activity_and_new_reason(self):
        search, matches = evaluated([venue("a", durations=(30, 15)), venue("b")])
        choices = api.valid_activity_choices([selection("a", reason="만료"), selection("b")], matches)
        result = api.ranked_activity_result(search, matches, choices, False, NOW + timedelta(seconds=1))
        extra = result["places"][1]["recommendation"]
        self.assertEqual(extra["activityID"], "a:rest:1")
        self.assertIn("15분", extra["reason"])
        self.assertNotIn("만료", extra["reason"])

    def test_indoor_supplement_precedes_outdoor_in_rain(self):
        venues = [venue(k) for k in "abcd"] + [
            venue("e", category="공원", indoorOutdoor="outdoor"), venue("f", indoorOutdoor="indoor"),
        ]
        search, matches = evaluated(venues)
        choices = api.valid_activity_choices([selection(k) for k in "abcd"], matches)
        result = api.ranked_activity_result(search, matches, choices, True, NOW)
        self.assertEqual([p["id"] for p in result["places"]], list("abcdf"))

    def test_expired_selection_uses_another_activity_without_reusing_reason(self):
        search, matches = evaluated([venue(durations=(30, 15))])
        choices = api.valid_activity_choices([selection("a")], matches)
        result = api.ranked_activity_result(search, matches, choices, False, NOW + timedelta(seconds=1))
        self.assertEqual(result["recommendationStatus"], "unavailable")
        activity = result["places"][0]["recommendation"]
        self.assertEqual(activity["activityID"], "a:rest:1")
        self.assertEqual(activity["totalDurationSeconds"], 900)
        self.assertEqual(activity["estimatedCostKRWPerPerson"], 5000)
        self.assertNotIn("reason", activity)
        expired = api.ranked_activity_result(search, matches, choices, False, NOW + timedelta(minutes=16))
        self.assertEqual(expired, {"places": []})

    def test_closing_time_is_rechecked_when_deadline_has_time_left(self):
        place = venue(details={"openingHoursByWeekday": {"tue": ["10:00~14:20"]}})
        search, matches = evaluated([place])
        self.assertEqual(len(matches), 1)
        result = api.ranked_activity_result(search, matches, {}, False, NOW + timedelta(seconds=1))
        self.assertEqual(result, {"places": []})

    def test_fallback_priorities_and_deterministic_ties(self):
        places = [
            venue("selected", indoorOutdoor="outdoor"), venue("preferred", indoorOutdoor="indoor"),
            venue("outside", 0, indoorOutdoor="outdoor"), venue("unknown", None),
            venue("free", 0), venue("costly", 2000), venue("short", 2000, (15, 10)),
            venue("walk", 0), venue("tie", 2000),
        ]
        places[0]["activities"][0]["type"] = "food"
        places[1]["activities"][0]["type"] = "culture"
        search, matches = evaluated(places, activityTypes=["food"], preferredActivityTypes=["culture"])
        for candidate in matches:
            if candidate.place["id"] == "walk":
                candidate.activities[0]["walkingDurationSeconds"] = 90
        result = api.ranked_activity_result(search, matches, {}, True, NOW)
        self.assertEqual([p["id"] for p in result["places"]], [
            "selected", "preferred", "free", "short", "costly", "tie", "unknown", "walk", "outside",
        ])
        self.assertEqual(result["places"][3]["recommendation"]["activityID"], "short:rest:1")
        self.assertNotIn("estimatedCostKRWPerPerson", result["places"][6]["recommendation"])

    def test_indoor_preference_survives_weather_failure_and_limits_to_ten(self):
        search, matches = evaluated(
            [venue("a", 0, indoorOutdoor="outdoor")] + [venue(str(n)) for n in range(15)],
            preferIndoor=True,
        )
        result = api.ranked_activity_result(search, matches, {}, None, NOW)
        self.assertEqual(len(result["places"]), 10)
        self.assertNotIn("a", [p["id"] for p in result["places"]])


class TopThreeTests(unittest.TestCase):
    def ordered_ids(self, others, *, rain=False, indoor=False, fallback=False, selected=("rest",)):
        places = [venue(key, indoorOutdoor="indoor") for key in "abc"] + others
        search, matches = evaluated(places, activityTypes=list(selected), preferIndoor=indoor)
        choices = {} if fallback else {
            p["id"]: (p["id"] + ":" + p["activities"][0]["type"] + ":0", "추천")
            for p in places
        }
        result = api.ranked_activity_result(search, matches, choices, rain, NOW)
        if fallback:
            self.assertEqual(result["recommendationStatus"], "unavailable")
            self.assertTrue(all("reason" not in p["recommendation"] for p in result["places"]))
        return [p["id"] for p in result["places"]]

    def test_same_activity_beats_an_earlier_alternative(self):
        book = venue("d", category="서점")
        book["activities"][0]["type"] = "solo"
        alternatives = [book, venue("e", category="공원"), venue("f", category="전시장")]
        self.assertEqual(self.ordered_ids(alternatives), list("abecdf"))

    def test_other_selected_activity_beats_unselected(self):
        book = venue("d", category="서점")
        book["activities"][0]["type"] = "solo"
        gallery = venue("e", category="전시장")
        gallery["activities"][0]["type"] = "culture"
        self.assertEqual(self.ordered_ids([book, gallery], selected=("rest", "culture")), list("abecd"))

    def test_no_suitable_alternative_keeps_order(self):
        park = venue("d", category="공원", indoorOutdoor="outdoor")
        self.assertEqual(self.ordered_ids([park], rain=True), list("abcd"))
        self.assertEqual(self.ordered_ids([park], indoor=True), list("abcd"))
        self.assertEqual(self.ordered_ids([venue("d")]), list("abcd"))
        self.assertEqual(self.ordered_ids([]), list("abc"))

    def test_fallback_also_balances_categories(self):
        self.assertEqual(self.ordered_ids([venue("d", category="공원")], fallback=True), list("abdc"))

    def test_existing_diversity_is_preserved(self):
        search, matches = evaluated([venue("a"), venue("b", category="서점"), venue("c"), venue("d")])
        choices = api.valid_activity_choices([selection(k) for k in "abcd"], matches)
        result = api.ranked_activity_result(search, matches, choices, False, NOW)
        self.assertEqual([p["id"] for p in result["places"]], list("abcd"))


class ActivityHandlerTests(unittest.TestCase):
    def setUp(self):
        stack = ExitStack()
        self.addCleanup(stack.close)
        stack.enter_context(patch.dict("os.environ", {
            "PLACES_S3_BUCKET": "test", "KAKAO_REST_API_KEY": "test", "GEMINI_API_KEY": "test",
        }, clear=True))
        stack.enter_context(patch.dict(api.walking_route_cache, clear=True))
        self.clock = stack.enter_context(patch.object(api, "datetime", wraps=datetime))
        self.clock.now.return_value = NOW
        self.s3 = stack.enter_context(patch.object(api, "s3_client")).return_value
        self.weather = stack.enter_context(patch.object(api, "get_rain_status", return_value=False))
        self.send = stack.enter_context(patch.object(api, "urlopen"))
        self.log = stack.enter_context(patch.object(api, "log_recommendation"))
        self.sleep = stack.enter_context(patch.object(api, "sleep"))

    def invoke(self, places, body=None, expected_status=200):
        self.s3.get_object.return_value = {"Body": io.StringIO(json.dumps({"places": places}))}
        event = {"body": json.dumps(request() if body is None else body)}
        result = api.lambda_handler(event, None)
        self.assertEqual(result["statusCode"], expected_status, result)
        return json.loads(result["body"])

    @staticmethod
    def upstream(data):
        stream = io.StringIO(json.dumps(data))
        stream.status = 200
        return stream

    def test_promotes_bookstore_without_extra_calls_and_signs_final_order(self):
        book = venue("d", category="서점")
        book["activities"][0]["type"] = "solo"
        places = [venue("a"), venue("b"), venue("c"), book]
        places[0]["latitude"] += 0.001
        entries = [selection(k, reason=k) for k in "abcd"]
        entries[-1]["activityID"] = "d:solo:0"
        self.send.side_effect = [
            self.upstream({"status": "OK", "route": {"properties": {"totalTime": 120}}}),
            self.upstream(payload(entries)),
        ]
        with patch.object(api, "detail_signing_key", return_value=b"x" * 32):
            result = self.invoke(places, request(activityTypes=["rest"]))
        self.assertEqual(self.send.call_count, 2)
        self.weather.assert_called_once()
        summary = json.loads(result["detailContext"]["summary"])
        expected = list(enumerate("abdc", 1))
        self.assertEqual([(p["rank"], p["placeID"]) for p in summary["candidates"]], expected)
        self.assertEqual([(p["recommendation"]["rank"], p["id"]) for p in result["places"]], expected)
        self.assertEqual([p["recommendation"]["reason"] for p in result["places"]], list("abdc"))

    def test_three_cafes_gain_two_categories_and_signed_ranks_without_extra_calls(self):
        venues = [venue(k) for k in "abcd"] + [venue("e", category="서점"), venue("f", category="전시장")]
        venues[4]["activities"][0]["type"] = "solo"
        venues[5]["activities"][0]["type"] = "culture"
        venues[4]["latitude"] += 0.001
        self.send.side_effect = [
            self.upstream({"status": "OK", "route": {"properties": {"totalTime": 120}}}),
            self.upstream(payload([selection(k, reason=k) for k in "bca"])),
        ]
        with patch.object(api, "detail_signing_key", return_value=b"x" * 32):
            result = self.invoke(venues, request(activityTypes=["rest"]))
        self.assertEqual(self.send.call_count, 2)
        self.weather.assert_called_once()
        self.assertNotIn("recommendationStatus", result)
        places = result["places"]
        self.assertEqual([p["id"] for p in places], list("bcfae"))
        self.assertEqual([p["recommendation"]["reason"] for p in places[:2]], ["b", "c"])
        self.assertEqual(places[3]["recommendation"]["reason"], "a")
        self.assertIn("22분", places[4]["recommendation"]["reason"])
        summary = json.loads(result["detailContext"]["summary"])
        self.assertEqual([(p["placeID"], p["activityID"], p["rank"]) for p in summary["candidates"]],
                         [(p["id"], p["recommendation"]["activityID"], i)
                          for i, p in enumerate(places, 1)])
        self.log.assert_any_call(None, "ranking_supplement", validPlaceCount=6,
                                 modelCount=3, supplementedCount=2)

    def test_saved_contract_through_handler(self):
        root = Path(__file__).resolve().parents[2]
        fixture = json.loads((root / "docs/specs/recommendation-cases.json").read_text())
        example = next(case for case in fixture["cases"] if case["id"] == "saved")
        expected = example["body"]["places"][0]
        data = json.loads((root / "backend/data/places.json").read_text())
        entry = selection(expected["id"], reason=expected["recommendation"]["reason"])
        self.send.side_effect = [
            self.upstream({"status": "OK", "route": {"properties": {"totalTime": 300}}}),
            self.upstream(payload([entry])),
        ]
        result = self.invoke(data["places"], fixture["savedRequest"])
        self.assertEqual(len(result["places"]), 1)
        self.assertEqual(result["places"][0]["recommendation"], expected["recommendation"])
        self.weather.assert_called_once()
        stages = [call.kwargs["stage"] for call in self.log.call_args_list if call.args[1] == "search_stage"]
        self.assertEqual(stages, ["s3", "weather", "kakao_walking", "gemini"])

    def test_bad_request_and_expiry_before_external_calls(self):
        for fields in ({"availableTime": "one_hour"}, {"deadline": None}, {"unknown": True}):
            result = self.invoke([], request(**fields), 400)
            self.assertEqual(result["error"]["code"], "invalid_request")
        self.assertEqual(self.invoke([], request(deadline=NOW.isoformat())), {"places": []})
        self.s3.get_object.assert_not_called()
        self.assertEqual(self.invoke([venue()], request(includedPlaceIDs=[])), {"places": []})
        self.weather.assert_not_called()
        self.send.assert_not_called()

    def test_partial_selection_keeps_original_numbers(self):
        self.send.return_value = self.upstream(payload([
            selection("bad"), dict(selection("b"), estimatedCostKRWPerPerson=0, activityName="오류"),
            selection("b"), selection("a", reason=" "),
        ]))
        result = self.invoke([venue("a"), venue("b")])
        self.assertEqual([p["id"] for p in result["places"]], ["b", "a"])
        self.assertNotIn("recommendationStatus", result)
        activity = result["places"][0]["recommendation"]
        self.assertEqual(activity["estimatedCostKRWPerPerson"], 5000)
        self.assertEqual(activity["activityName"], "휴식")
        self.assertEqual(activity["rank"], 1)

    def test_timeout_invalid_output_or_empty_selection_returns_fallback(self):
        for upstream in (TimeoutError(), self.upstream({}), self.upstream(payload([selection("wrong")])),
                         self.upstream(payload([])), self.upstream({"candidates": [{"finishReason": "MAX_TOKENS"}]})):
            with self.subTest(upstream=upstream):
                self.send.side_effect = [upstream]
                result = self.invoke([venue()])
                self.assertEqual(result["recommendationStatus"], "unavailable")
                activity = result["places"][0]["recommendation"]
                self.assertEqual(activity["totalDurationSeconds"], 1200)
                self.assertNotIn("reason", activity)

    def test_two_503s_and_partial_walking_preserve_both_statuses(self):
        self.send.side_effect = [HTTPError("test", 503, "busy", {}, io.BytesIO()) for _ in range(2)]
        with patch.object(api, "WALKING_ROUTE_LIMIT", 1):
            result = self.invoke([venue("a"), venue("b")])
        self.assertEqual(self.send.call_count, 2)
        self.sleep.assert_called_once_with(0.5)
        self.assertEqual(result["searchStatus"], "walking_evaluation_incomplete")
        self.assertEqual(result["recommendationStatus"], "unavailable")
        self.assertEqual(result["places"][0]["recommendation"]["activityID"], "a:rest:0")

    def test_walk_failure_incomplete_and_data_failure(self):
        with patch.object(api, "walking_time_seconds", return_value=(None, "failed")):
            failed = self.invoke([venue()], expected_status=503)
            self.assertEqual(failed["error"]["code"], "walking_route_unavailable")
        with patch.object(api, "WALKING_ROUTE_LIMIT", 0):
            result = self.invoke([venue()])
            self.assertEqual(result, {"places": [], "searchStatus": "walking_evaluation_incomplete"})
        with patch.object(api.LOGGER, "exception"):
            failed = self.invoke(None, expected_status=503)
            self.assertEqual(failed["error"]["code"], "place_data_unavailable")
        self.send.assert_not_called()

    def test_expiry_while_waiting_uses_remaining_candidates_once(self):
        self.clock.now.side_effect = [NOW, NOW, NOW + timedelta(seconds=5)]
        self.send.return_value = self.upstream(payload([selection("a")]))
        result = self.invoke([venue("a", durations=(30,)), venue("b")])
        self.assertEqual([p["id"] for p in result["places"]], ["b"])
        self.assertEqual(result["recommendationStatus"], "unavailable")
        self.send.assert_called_once()

    def test_expiry_before_or_after_generation_is_empty(self):
        later = NOW + timedelta(seconds=5)
        self.clock.now.side_effect = [NOW, later]
        self.assertEqual(self.invoke([venue(durations=(30,))]), {"places": []})
        self.send.assert_not_called()
        self.clock.now.side_effect = [NOW, NOW, later]
        self.send.return_value = self.upstream(payload([selection("a")]))
        self.assertEqual(self.invoke([venue(durations=(30,))]), {"places": []})
        self.send.assert_called_once()

    def test_twelve_verified_places_complete_search_and_request_diverse_top_three(self):
        ids = [f"place-{i:02}" for i in range(30)]
        self.send.return_value = self.upstream(payload([selection(key) for key in ids]))
        result = self.invoke([venue(key) for key in ids])
        body = json.loads(self.send.call_args.args[0].data)
        data = json.loads(body["contents"][0]["parts"][0]["text"])
        self.assertEqual(len(data["candidates"]), 12)
        self.assertIn("첫 3곳", str(body))
        self.assertEqual(len(result["places"]), 10)
        self.assertNotIn("searchStatus", result)

    @patch.object(api, "WALKING_CANDIDATE_TARGET", 20)
    def test_twenty_places_return_ten_ranked_in_model_order(self):
        ids = [f"place-{i:02}" for i in range(20)]
        self.send.return_value = self.upstream(payload([selection(key) for key in reversed(ids)]))
        result = self.invoke([venue(key) for key in ids])
        self.send.assert_called_once()
        body = json.loads(self.send.call_args.args[0].data)
        data = json.loads(body["contents"][0]["parts"][0]["text"])
        self.assertEqual(len(data["candidates"]), 20)
        self.assertEqual([p["id"] for p in result["places"]], ids[::-1][:10])
        self.assertEqual([p["recommendation"]["rank"] for p in result["places"]], list(range(1, 11)))
        self.assertNotIn("searchStatus", result)
        self.assertNotIn("recommendationStatus", result)
