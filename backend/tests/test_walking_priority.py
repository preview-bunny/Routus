import unittest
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
        def priority(key, kind, setting, price=5000, rain=True):
            place = venue(key, indoorOutdoor=setting, price=price)
            place["activities"][0]["type"] = kind
            return api.walking_priority(search, candidate(place, 0), rain).order

        self.assertLess(priority("a", "rest", "outdoor"), priority("b", "food", "indoor"))
        self.assertLess(priority("b", "rest", "indoor"), priority("a", "rest", "outdoor"))
        self.assertLess(priority("b", "food", "indoor"), priority("a", "solo", "indoor"))
        self.assertLess(priority("b", "food", "indoor", 0), priority("a", "food", "indoor"))
        place = venue()
        place["details"]["openingHoursByWeekday"] = {"tue": ["13:00~14:19"]}
        self.assertEqual(api.walking_priority(search, candidate(place, 0), False).time_band, 2)
