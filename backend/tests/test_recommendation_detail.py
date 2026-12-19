import io
import json
import secrets
import unittest
from unittest.mock import patch

from backend import lambda_function as api
from backend.tests.test_activity_candidates import NOW, venue
from backend.tests.test_activity_ranking import evaluated
from backend.tests.test_recommendation_context import KEY_NAME


def comparison(key):
    return {
        "placeID": key, "activityID": f"{key}:rest:0",
        "advantage": "비용을 아낄 수 있어요.", "tradeoff": "활동이 더 길어요.",
    }


def explanation(**changes):
    return {
        "placeID": "a", "activityID": "a:rest:0", "reason": "잠시 쉬기 좋아요.",
        "steps": [{"minutes": 5, "text": "주위를 둘러보세요."},
                  {"minutes": 20, "text": "편하게 쉬세요."}],
        "keywords": ["휴식"], "comparisons": [comparison("d")], **changes,
    }


def gemini_response(output, finish="STOP"):
    result = io.StringIO(json.dumps({"candidates": [{
        "finishReason": finish, "content": {"parts": [{"text": json.dumps(output)}]},
    }]}))
    result.status = 200
    return result


class DetailFixture(unittest.TestCase):
    def setUp(self):
        env = patch.dict("os.environ", {KEY_NAME: secrets.token_hex(32), "GEMINI_API_KEY": "test"})
        env.start()
        self.addCleanup(env.stop)

    def request(self, rain=True, consent=True, fallback=False, durations=(25, 20, 20, 20)):
        places = [venue(key, price=i * 500, durations=(minutes,))
                  for i, (key, minutes) in enumerate(zip("abcdefghij", durations))]
        search, candidates = evaluated(places, preferredActivityTypes=["rest"])
        choices = {p["id"]: (p["id"] + ":rest:0", "목록 이유") for p in places}
        result = api.ranked_activity_result(search, candidates, {} if fallback else choices, rain, NOW)
        return {
            "detailContext": result["detailContext"], "placeID": "a", "activityID": "a:rest:0",
            "hiddenPlaceIDs": [], "allowPersonalization": consent,
        }


class DetailGenerationTests(DetailFixture):
    def generate(self, request, output):
        summary = api.verify_detail_request(request, NOW)
        with patch.object(api, "urlopen", return_value=gemini_response(output)) as send:
            result = api.request_activity_detail(summary, None)
        body = json.loads(send.call_args.args[0].data)
        data = json.loads(body["contents"][0]["parts"][0]["text"])
        return result, data, body["generationConfig"]["responseJsonSchema"]

    def test_ten_results_fourth_rank_comparison_and_25_minutes(self):
        request = self.request(durations=(25,) + (20,) * 9)
        output = explanation(personalization="선호하는 휴식 활동이에요.")
        result, data, schema = self.generate(request, output)
        self.assertEqual(result, output)
        self.assertEqual(data["onsiteMinutes"], 25)
        self.assertEqual(data["selected"]["estimatedCostKRWPerPerson"], 0)
        self.assertEqual([c["rank"] for c in data["candidates"]], list(range(2, 11)))
        self.assertEqual(data["preferredActivityTypes"], ["rest"])
        self.assertTrue(data["isRaining"])
        self.assertIn("personalization", schema["properties"])
        self.assertNotIn("personalization", schema["required"])
        for key in ("signature", "summary", "searchID", "deadline", "latestArrivalAt", "requestedAt"):
            self.assertNotIn(key, json.dumps(data))

    def test_no_weather_or_consent_and_hidden_places(self):
        request = self.request(rain=None)
        request.pop("allowPersonalization")
        request["hiddenPlaceIDs"] = ["b", "c", "d"]
        result, data, schema = self.generate(request, explanation(comparisons=[], personalization="제외"))
        self.assertEqual(result, explanation(comparisons=[]))
        self.assertEqual(data["candidates"], [])
        self.assertNotIn("preferredActivityTypes", data)
        self.assertNotIn("personalization", schema["properties"])
        self.assertNotIn("isRaining", data)

    def test_reject_invalid_steps_text_and_selection(self):
        summary = api.verify_detail_request(self.request(), NOW)
        cases = [
            {"placeID": "b"}, {"activityID": "b:rest:0"}, {"reason": " "},
            {"keywords": [None]}, {"keywords": []}, {"steps": []},
            {"steps": [{"minutes": 25, "text": ""}]},
        ]
        for minutes in (24, 26, 25.0, True, None, -1, 0):
            cases.append({"steps": [{"minutes": minutes, "text": "쉬어요."}]})
        for changes in cases:
            with self.subTest(changes=changes), self.assertRaises(api.RecommendationError):
                api.validated_detail(explanation(**changes), summary)

    def test_reject_self_hidden_unknown_mismatched_duplicate_or_excess_comparisons(self):
        summary = api.verify_detail_request(dict(self.request(), hiddenPlaceIDs=["c"]), NOW)
        for items in (
            [comparison("a")], [comparison("c")], [comparison("z")],
            [dict(comparison("d"), activityID="b:rest:0")], [comparison("d")] * 2,
            [comparison(key) for key in "bcd"], [None],
        ):
            with self.subTest(items=items), self.assertRaises(api.RecommendationError):
                api.validated_detail(explanation(comparisons=items), summary)
