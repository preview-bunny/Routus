import json
import unittest
from pathlib import Path
from unittest.mock import patch

from backend import lambda_function as api
from backend.tests.test_activity_candidates import NOW, request, venue


def search_for(**preferences):
    return api.parse_activity_search(request(**preferences), NOW)


def candidate(place, distance):
    return api.ActivityCandidate(
        place, distance, api.activity_candidates(search_for(), [place], [])[0].activities, [], False
    )


class WalkingPriorityTests(unittest.TestCase):
    def test_distance_same_location_cache_and_expiry(self):
        origin = search_for().origin
        item = candidate(venue(), 0)
        self.assertEqual(api.estimated_walking_seconds(origin, item), 0)
        item.place["latitude"] += 0.001
        item.distance = 500
        key = origin, (item.place["latitude"], item.place["longitude"])
        with patch.dict(api.walking_route_cache, clear=True), patch.object(api, "monotonic") as now:
            now.return_value = 1
            self.assertEqual(api.estimated_walking_seconds(origin, item), 550)
            api.walking_route_cache[key] = (301, 702)
            self.assertEqual(api.estimated_walking_seconds(origin, item), 702)
            now.return_value = 301
            self.assertEqual(api.estimated_walking_seconds(origin, item), 550)

    def test_estimate_does_not_remove_activity_or_replace_actual_walk(self):
        search = search_for()
        item = candidate(venue(durations=(25, 29), latitude=37.548), 400)
        for walk, band in [(300, 0), (301, 1), (420, 1), (421, 2)]:
            with patch.object(api, "estimated_walking_seconds", return_value=walk):
                self.assertEqual(api.walking_priority(search, item, False).time_band, band)
        with patch.object(api, "walking_time_seconds", return_value=(60, "resolved")):
            result = api.evaluate_activity_candidates(search, [item], "test")
        self.assertEqual([a["totalDurationSeconds"] for a in result.candidates[0].activities],
                         [1560, 1800])

    def test_selection_indoor_preference_cost_and_closing_time(self):
        search = search_for(activityTypes=["rest"], preferredActivityTypes=["food"])

        def priority(key, kind, setting, price=5000):
            place = venue(key, indoorOutdoor=setting, price=price)
            place["activities"][0]["type"] = kind
            return api.walking_priority(search, candidate(place, 0), True).order

        self.assertLess(priority("a", "rest", "outdoor"), priority("b", "food", "indoor"))
        self.assertLess(priority("b", "rest", "indoor"), priority("a", "rest", "outdoor"))
        self.assertLess(priority("b", "food", "indoor"), priority("a", "solo", "indoor"))
        self.assertLess(priority("b", "food", "indoor", 0), priority("a", "food", "indoor"))
        place = venue()
        place["details"]["openingHoursByWeekday"] = {"tue": ["13:00~14:19"]}
        self.assertEqual(api.walking_priority(search, candidate(place, 0), False).time_band, 2)


def option(key, category, *types, indoor=True):
    place = venue(key, category=category, indoorOutdoor="indoor" if indoor else "outdoor")
    place["activities"] = [
        {"name": kind, "type": kind, "durationMinutes": 15} for kind in types
    ]
    return candidate(place, 0)


class BalancedWalkingTests(unittest.TestCase):
    def select(self, items, types=(), rain=False, **preferences):
        search = search_for(activityTypes=list(types), **preferences)
        with patch.object(api, "walking_time_seconds", return_value=(30, "resolved")):
            return api.evaluate_activity_candidates(search, items, "test", rain).candidates

    def test_eight_matches_four_alternatives_and_three_categories(self):
        items = [option(f"a{i}", "카페", "rest") for i in range(12)]
        items += [option(f"b{i}", "서점", "rest") for i in range(6)]
        items += [option(f"c{i}", "전시장", "culture") for i in range(6)]
        result = self.select(items[::-1], ["rest"])
        self.assertEqual([c.place["category"] for c in result], ["카페"] * 4 + ["서점"] * 4 + ["전시장"] * 4)
        self.assertEqual(result, self.select(items, ["rest"]))

    def test_multiple_types_share_slots_without_dropping_activities(self):
        items = [option(f"{kind}{i}", "공간", kind)
                 for kind in ("rest", "food", "solo", "walk") for i in range(10)]
        items.append(option("a", "공간", "rest", "food"))
        result = self.select(items, ["rest", "food", "solo"])
        self.assertEqual(len({c.place["id"] for c in result}), 12)
        self.assertEqual(len(result[0].activities), 2)
        kinds = [c.activities[0]["activityType"] for c in result]
        self.assertEqual(sorted(kinds.count(t) for t in ("rest", "food", "solo")), [2, 3, 3])
        self.assertEqual(kinds.count("walk"), 4)

    def test_no_selection_and_category_relaxation(self):
        cafes = [option(f"a{i}", "카페", "rest") for i in range(14)]
        books = [option(f"b{i}", "서점", "rest") for i in range(7)]
        self.assertEqual(sum(c.place["category"] == "카페" for c in self.select(cafes + books)), 6)
        self.assertEqual(len(self.select(cafes, ["food"])), 12)
        self.assertEqual(len(self.select(books, ["rest"])), 7)

    def test_weather_and_indoor_preference_override_category_cap(self):
        items = [option(f"a{i}", "공원", "walk", indoor=False) for i in range(8)]
        items += [option(f"b{i}", "서점", "rest") for i in range(12)]
        for rain, prefer in [(True, False), (None, True), (False, True)]:
            result = self.select(items, ["rest"], rain, preferIndoor=prefer)
            self.assertTrue(all(api.is_indoor(c.place) for c in result))
        self.assertEqual(self.select(items, rain=None)[0].place["category"], "공원")


class AdaptiveWalkingTests(unittest.TestCase):
    def test_refill_six_at_a_time_and_stop_at_target(self):
        places = [venue(f"{i:02}") for i in range(30)]
        search = search_for()
        matches = api.activity_candidates(search, places, [])
        for failures, expected in [(0, 12), (1, 18), (6, 18), (7, 24), (13, 24)]:
            def route(origin, place, api_key, deadline):
                return (None, "failed") if int(place["id"]) < failures else (60, "resolved")

            with self.subTest(failures=failures), patch.object(
                api, "walking_time_seconds", side_effect=route
            ) as walking:
                result = api.evaluate_activity_candidates(search, matches, "test")
                self.assertEqual(walking.call_count, expected)
                self.assertEqual(len(result.candidates), expected - failures)
                self.assertEqual(result.incomplete, failures > 12)
                self.assertEqual(result.counts["targetReached"], failures <= 12)
                self.assertEqual(result.counts["notEvaluatedCount"], 30 - expected)
                self.assertEqual(result.counts["routeFailedCount"], failures)

    def test_failed_alternative_is_replaced_before_more_selected_places(self):
        items = [option(f"a{i}", "카페", "rest") for i in range(16)]
        items += [option(f"b{i}", "서점", "solo") for i in range(5)]

        def route(origin, place, api_key, deadline):
            return (None, "failed") if place["id"] == "b0" else (60, "resolved")

        with patch.object(api, "walking_time_seconds", side_effect=route):
            result = api.evaluate_activity_candidates(search_for(activityTypes=["rest"]), items, "test")
        self.assertEqual(result.candidates[11].place["id"], "b4")
        self.assertEqual(result.counts["categoryCount"], 2)
        self.assertFalse(result.incomplete)

    def test_no_new_batch_when_time_budget_expires(self):
        search = search_for()
        items = api.activity_candidates(search, [venue(str(i)) for i in range(30)], [])
        with patch.object(api, "monotonic", side_effect=[0, 0, 4]), patch.object(
            api, "walking_time_seconds", return_value=(60, "resolved")
        ) as walking:
            result = api.evaluate_activity_candidates(search, items, "test")
        self.assertEqual(walking.call_count, 6)
        self.assertTrue(result.incomplete)
        self.assertEqual(result.counts["notEvaluatedCount"], 24)

    def test_actual_times_override_estimate_and_cached_candidates_skip_network(self):
        search = search_for()
        places = [venue(str(i), durations=(25,), latitude=37.545 + i / 100000) for i in range(15)]
        matches = api.activity_candidates(search, places, [])
        with patch.dict(api.walking_route_cache, clear=True), patch.object(
            api, "monotonic", return_value=1
        ), patch.object(api, "urlopen") as send:
            for i, place in enumerate(places):
                key = search.origin, (place["latitude"], place["longitude"])
                api.walking_route_cache[key] = (301, 301 if i < 3 else 300)
            result = api.evaluate_activity_candidates(search, matches, "test")
        send.assert_not_called()
        self.assertEqual(result.counts["routeCacheHitCount"], 12)
        self.assertEqual({c.place["id"] for c in result.candidates}, {str(i) for i in range(3, 15)})
        self.assertTrue(all(c.activities[0]["walkingDurationSeconds"] == 300 for c in result.candidates))


class DemoWalkingTests(unittest.TestCase):
    def test_station_searches_respect_scope_and_verified_times(self):
        root = Path(__file__).resolve().parents[2]
        data = json.loads((root / "backend/data/places.json").read_text())
        for lat, lon in [(37.544628, 127.055983), (37.49795, 127.02762)]:
            for keyword, rain in [("", False), ("", True), ("카페", False)]:
                body = dict(request(activityTypes=["rest"]), keyword=keyword,
                            center={"latitude": lat, "longitude": lon},
                            filters={"maxDistanceMeters": 500})
                search = api.parse_activity_search(body, NOW)
                matches = api.activity_candidates(search, data["places"], data["events"])
                with self.subTest(lat=lat, keyword=keyword, rain=rain), patch.object(
                    api, "walking_time_seconds", return_value=(120, "resolved")
                ) as walking:
                    result = api.evaluate_activity_candidates(search, matches, "test", rain)
                    self.assertEqual(walking.call_count, min(12, len(matches)))
                    self.assertTrue(result.candidates)
                    if not keyword:
                        self.assertEqual(len(result.candidates), 12)
                        self.assertGreaterEqual(result.counts["categoryCount"], 3)
                    for item in result.candidates:
                        if keyword:
                            self.assertIn(keyword, item.place["name"] + item.place["category"])
                        if rain:
                            self.assertTrue(api.is_indoor(item.place))
                        for activity in item.activities:
                            self.assertEqual(activity["walkingDurationSeconds"], 120)
                            self.assertLessEqual(activity["totalDurationSeconds"], 1800)
