import io
import json
import unittest
from datetime import timedelta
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
    def test_preserves_only_surviving_choices_and_reassigns_ranks(self):
        search, matches = evaluated([venue("a", durations=(30,)), venue("b"), venue("c"), venue("d")])
        choices = api.valid_activity_choices([selection("a"), selection("d"), selection("b")], matches)
        result = api.ranked_activity_result(search, matches, choices, False, NOW + timedelta(seconds=1))
        self.assertEqual([p["id"] for p in result["places"]], ["d", "b"])
        self.assertNotIn("recommendationStatus", result)
        for rank, place in enumerate(result["places"], 1):
            self.assertEqual(place["recommendation"]["rank"], rank)
            self.assertEqual(place["recommendation"]["calculatedAt"], "2026-12-22T14:00:01+09:00")
            self.assertNotIn("activities", place)
            self.assertNotIn("isMock", place)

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
