import io
import json
import unittest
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
