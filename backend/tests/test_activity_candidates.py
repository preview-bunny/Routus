import io
import json
import unittest
from datetime import datetime, timedelta
from pathlib import Path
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
