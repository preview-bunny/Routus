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


class AdmissionTests(unittest.TestCase):
    def options(self, departure=NOW, walking=300, minutes=25, hours=None, events=None, **fields):
        place = venue(durations=(minutes,), details={"openingHoursByWeekday": hours}, **fields)
        candidate = candidates([place], events)[0]
        return api.eligible_activities(candidate, walking, departure, departure + timedelta(minutes=30))

    def test_exact_deadline_and_unverified_hours(self):
        option = self.options()[0]
        self.assertEqual(option["totalDurationSeconds"], 1800)
        self.assertEqual(option["latestArrivalAt"], "2026-12-22T14:05:00+09:00")
        self.assertFalse(option["hoursVerified"])
        self.assertNotIn("earliestArrivalAt", option)
        self.assertFalse(self.options(walking=301))

    def test_arrival_open_close_break_and_holiday(self):
        hours = {"tue": ["14:05~14:30", "15:00~18:00"]}
        option = self.options(hours=hours)[0]
        self.assertTrue(option["hoursVerified"])
        self.assertEqual(option["earliestArrivalAt"], "2026-12-22T14:05:00+09:00")
        self.assertFalse(self.options(hours=hours, walking=299))
        self.assertFalse(self.options(hours={"tue": ["13:00~14:29", "14:30~18:00"]}))
        self.assertFalse(self.options(hours={"tue": []}))

    def test_previous_evening_and_arrival_after_midnight(self):
        hours = {"tue": ["22:00~01:00"], "wed": []}
        departure = NOW.replace(hour=23, minute=58)
        self.assertEqual(self.options(departure, hours=hours)[0]["earliestArrivalAt"],
                         "2026-12-22T22:00:00+09:00")
        self.assertFalse(self.options(departure + timedelta(minutes=33), hours=hours))

    def test_event_inclusive_dates_and_last_entry(self):
        event = {
            "placeID": "a", "title": "특별전", "startsOn": "2026-12-22", "endsOn": "2026-12-23",
            "dailyHours": {"opensAt": "14:00", "closesAt": "15:00", "lastEntryAt": "14:05"},
        }
        for day, expected in ((21, False), (22, True), (23, True), (24, False)):
            options = self.options(NOW.replace(day=day), events=[event], hoursSource="eventSchedule")
            self.assertEqual(bool(options), expected)
        self.assertFalse(self.options(NOW + timedelta(seconds=1), events=[event], hoursSource="eventSchedule"))
        self.assertFalse(self.options(hours={"tue": ["13:00~14:20"]}, events=[event],
                                      hoursSource="eventSchedule"))
        candidate = candidates([venue()], [event], keyword="특별전")[0]
        options = api.eligible_activities(candidate, 300, NOW, NOW + timedelta(hours=1))
        self.assertEqual(options[0]["latestArrivalAt"], "2026-12-22T14:05:00+09:00")
        self.assertEqual(options[0]["eventTitle"], "특별전")
        self.assertFalse(api.eligible_activities(candidate, 301, NOW, NOW + timedelta(hours=1)))


class WalkingEvaluationTests(unittest.TestCase):
    def evaluate(self, places, times, **preferences):
        search = api.parse_activity_search(request(**preferences), NOW)
        matches = api.activity_candidates(search, places, [])

        def route(origin, place, api_key, deadline):
            return times[place["id"]]

        with patch.object(api, "walking_time_seconds", side_effect=route) as walking:
            result = api.evaluate_activity_candidates(search, matches, "test")
        self.assertLessEqual(walking.call_count, 24)
        return result

    def test_target_preserves_tie_order_and_all_valid_activities(self):
        places = [venue(f"{n:02}", durations=(25, 26, 15)) for n in reversed(range(30))]
        places[0]["latitude"] += 0.0001
        places[-1]["latitude"] += 0.001
        times = {p["id"]: (300, "resolved") for p in places}
        result = self.evaluate(places, times)
        self.assertEqual([c.place["id"] for c in result.candidates], [f"{n:02}" for n in range(1, 13)])
        self.assertEqual([a["totalDurationSeconds"] for a in result.candidates[0].activities], [1800, 1200])
        self.assertEqual(result.counts["kakaoRequestCount"], 12)
        self.assertEqual(result.counts["notEvaluatedCount"], 18)
        self.assertTrue(result.counts["targetReached"])
        self.assertEqual(result.counts["overTimeCount"], 0)
        self.assertFalse(result.incomplete)
        self.assertFalse(result.walking_unavailable)

    def test_failure_has_priority_over_skipped_and_over_time(self):
        places = [venue(str(n)) for n in range(25)]
        times = {p["id"]: (601, "resolved") for p in places}
        limited = self.evaluate(places, times)
        self.assertEqual(limited.candidates, [])
        self.assertTrue(limited.incomplete)
        self.assertFalse(limited.walking_unavailable)
        times["0"] = (None, "failed")
        failed = self.evaluate(places, times)
        self.assertTrue(failed.walking_unavailable)
        self.assertFalse(failed.incomplete)
        times["1"] = (600, "cached")
        partial = self.evaluate(places, times)
        self.assertTrue(partial.incomplete)
        self.assertFalse(partial.walking_unavailable)
        self.assertEqual(partial.counts["routeCacheHitCount"], 1)
        self.assertEqual(len(partial.candidates), 1)

    def test_cached_walk_rechecks_deadline_and_preserves_true_empty(self):
        places = [venue()]
        times = {"a": (600, "cached")}
        self.assertEqual(len(self.evaluate(places, times).candidates), 1)
        empty = self.evaluate(places, times, deadline="2026-12-22T14:29:59+09:00")
        self.assertFalse(empty.candidates)
        self.assertFalse(empty.incomplete)
        self.assertFalse(empty.walking_unavailable)
        self.assertEqual(empty.counts["kakaoRequestCount"], 0)

    def test_expired_or_empty_scope_skips_routes(self):
        for fields in ({"deadline": NOW.isoformat()}, {"includedPlaceIDs": []}):
            result = self.evaluate([venue()], {}, **fields)
            self.assertFalse(result.candidates)
            self.assertFalse(result.incomplete)
            self.assertEqual(result.counts["kakaoRequestCount"], 0)

    def test_saved_demo_request_through_route_cache(self):
        root = Path(__file__).resolve().parents[2]
        example = json.loads((root / "docs/specs/recommendation-cases.json").read_text())
        data = json.loads((root / "backend/data/places.json").read_text())
        search = api.parse_activity_search(example["savedRequest"], NOW)
        matches = api.activity_candidates(search, data["places"], data["events"])
        response = {"status": "OK", "route": {"properties": {"totalTime": 300}}}
        with patch.dict(api.walking_route_cache, clear=True), patch.object(api, "urlopen") as upstream:
            upstream.return_value = io.StringIO(json.dumps(response))
            first = api.evaluate_activity_candidates(search, matches, "test")
            second = api.evaluate_activity_candidates(search, matches, "test")
            upstream.assert_called_once()
        self.assertEqual(first.counts["kakaoRequestCount"], 1)
        self.assertEqual(second.counts["routeCacheHitCount"], 1)
        self.assertEqual(first.candidates, second.candidates)
        self.assertEqual(len(first.candidates), 1)
        expected = example["cases"][0]["body"]["places"][0]["recommendation"]
        self.assertEqual(first.candidates[0].activities,
                         [{k: v for k, v in expected.items() if k not in ("reason", "rank")}])
