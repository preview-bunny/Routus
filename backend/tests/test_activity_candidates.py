import io
import io
import json
import unittest
from datetime import datetime, timedelta
from pathlib import Path
from unittest.mock import patch
from unittest.mock import patch

from backend import lambda_function as api


NOW = datetime(2026, 12, 22, 14, tzinfo=api.SEOUL_TIME_ZONE)
CENTER = {"latitude": 37.544628, "longitude": 127.055983}


def request(**preferences):
    return {
        "mode": "conditions", "center": CENTER,
        "recommendationPreferences": {
            "availableMinutes": 30, "deadline": "2026-12-22T05:30:00Z", **preferences,
        },
    }


class ActivitySearchTests(unittest.TestCase):
    def test_legacy_modes_keep_their_contract(self):
        for mode in ("keyword", "nearby", "conditions"):
            self.assertIsNone(api.parse_activity_search({"mode": mode}, NOW))
        for old in ({"availableTime": "30_minutes"}, {"activityTypes": ["rest"]}):
            self.assertIsNone(api.parse_activity_search({"recommendationPreferences": old}, NOW))

    def test_deadline_uses_shorter_limit_and_preserves_expiry(self):
        for minutes in (5, 30, 180):
            search = api.parse_activity_search(request(availableMinutes=minutes), NOW)
            self.assertEqual(search.deadline, NOW + timedelta(minutes=min(minutes, 30)))
        self.assertEqual(api.parse_activity_search(request(), NOW + timedelta(hours=1)).deadline,
                         NOW + timedelta(minutes=30))
        self.assertEqual(api.parse_activity_search(request(deadline="2026-12-22T14:01:00+09:00"), NOW).deadline,
                         NOW + timedelta(minutes=1))

    def test_reject_invalid_new_requests(self):
        invalid = [
            {"availableTime": "30_minutes"}, {"unexpected": 1}, {"preferIndoor": 1},
            {"activityTypes": ["unknown"]}, {"preferredActivityTypes": ["rest", "walk", "date"]},
            {"includedPlaceIDs": "a"}, {"excludedPlaceIDs": [None]}, {"activityTypes": None},
            {"deadline": "2026-12-22T14:30:00"}, {"deadline": "2026-02-30T10:00:00Z"},
            {"deadline": None}, {"preferredActivityTypes": ["bad"]},
        ]
        invalid.extend({"availableMinutes": value} for value in (None, True, 5.0, 0, 16, 185))
        for fields in invalid:
            with self.subTest(fields=fields), self.assertRaises(ValueError):
                api.parse_activity_search(request(**fields), NOW)
        for key in ("availableMinutes", "deadline"):
            body = request()
            del body["recommendationPreferences"][key]
            with self.assertRaises(ValueError):
                api.parse_activity_search(body, NOW)
        for fields in ({"mode": "keyword"}, {"center": {}}, {"keyword": 1},
                       {"filters": {"maxBudgetKRWPerPerson": False}}, {"unknown": 1}):
            with self.subTest(fields=fields), self.assertRaises(ValueError):
                api.parse_activity_search({**request(), **fields}, NOW)

    def test_saved_request_and_defaults(self):
        path = Path(__file__).resolve().parents[2] / "docs/specs/recommendation-cases.json"
        search = api.parse_activity_search(json.loads(path.read_text())["savedRequest"], NOW)
        self.assertEqual(search.included_ids, {"mock-seongsu-cafe-001"})
        self.assertEqual(search.activity_types, ("rest",))
        self.assertEqual(search.preferred_types, ("culture",))
        self.assertTrue(search.prefer_indoor)
        self.assertEqual(search.max_budget, 5000)
        self.assertIsNone(api.parse_activity_search(request(), NOW).included_ids)
        self.assertEqual(api.parse_activity_search(request(includedPlaceIDs=[]), NOW).included_ids, set())


def venue(key="a", price=5000, durations=(20,), **fields):
    return {
        "id": key, "name": "카페 " + key, "category": "카페", "isMock": True,
        **CENTER, "details": {"priceKRWPerPerson": price},
        "activities": [
            {"name": "휴식", "type": "rest", "durationMinutes": minutes}
            for minutes in durations
        ],
        **fields,
    }


def candidates(places, events=None, *, filters=None, keyword="", **preferences):
    body = dict(request(**preferences), filters=filters or {}, keyword=keyword)
    return api.activity_candidates(api.parse_activity_search(body, NOW), places, events)


class CandidateTests(unittest.TestCase):
    def test_s3_preserves_mock_flag_and_all_demo_activities(self):
        path = Path(__file__).resolve().parents[1] / "data/places.json"
        with patch.dict("os.environ", {"PLACES_S3_BUCKET": "demo"}), patch.object(api, "s3_client") as client:
            client.return_value.get_object.return_value = {"Body": io.BytesIO(path.read_bytes())}
            places, events = api.load_place_data()
        self.assertEqual(len(places), 333)
        matches = candidates(places, events, availableMinutes=180, deadline="2026-12-22T17:00:00+09:00")
        self.assertEqual(len(matches), 330)
        ids = {option["activityID"] for item in matches for option in item.activities}
        self.assertEqual(len(ids), 642)
        self.assertIn("mock-seongsu-cafe-001:rest:0", ids)

    def test_inclusion_before_limit_and_exclusion_wins(self):
        places = [venue(str(i)) for i in range(40)] + [venue("real", isMock=False)]
        self.assertFalse(candidates(places, includedPlaceIDs=[]))
        result = candidates(places, includedPlaceIDs=["39", "39", "missing", "real", "1"],
                            excludedPlaceIDs=["1"])
        self.assertEqual([item.place["id"] for item in result], ["39"])

    def test_budget_distance_keyword_and_original_activity_index(self):
        places = [venue("free", 0), venue("unknown", None), venue("over", 5001),
                  venue("paid", 5000, (40, 20, 10)), venue("far", 0, latitude=37.6)]
        def keys(budget):
            return [item.place["id"] for item in candidates(
                places, filters={"maxBudgetKRWPerPerson": budget, "maxDistanceMeters": 500})]
        self.assertEqual(keys(0), ["free"])
        self.assertEqual(keys(5000), ["free", "paid"])
        self.assertNotIn("estimatedCostKRWPerPerson", candidates(places, keyword="unknown")[0].activities[0])
        result = candidates(places, keyword="PAID", activityTypes=["food"])
        self.assertEqual([a["activityID"] for a in result[0].activities], ["paid:rest:1", "paid:rest:2"])
        self.assertEqual(result[0].activities[0]["estimatedCostKRWPerPerson"], 5000)
        self.assertEqual(len(places[3]["activities"]), 3)
