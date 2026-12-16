import io
import json
import unittest
from contextlib import ExitStack
from datetime import datetime, timezone
from urllib.error import HTTPError
from urllib.parse import parse_qs, urlsplit
from unittest.mock import Mock, patch

from backend import lambda_function


CENTER = {"latitude": 37.544628, "longitude": 127.055983}
RECOMMENDATION = {"activityName": "전시 관람", "reason": "테스트 추천 이유입니다."}


def place(place_id, name, *, latitude_offset=0, **fields):
    return {
        "id": place_id,
        "name": name,
        "category": "전시장",
        "latitude": CENTER["latitude"] + latitude_offset,
        "longitude": CENTER["longitude"],
        **fields,
    }


class PlaceSearchTests(unittest.TestCase):
    def setUp(self):
        patches = ExitStack()
        self.addCleanup(patches.close)
        patches.enter_context(patch.dict("os.environ", {
            "PLACES_S3_BUCKET": "test-places",
            "PLACES_S3_KEY": "demo/seongsu.json",
            "GEMINI_API_KEY": "test-key",
        }, clear=True))
        self.clock = patches.enter_context(patch.object(lambda_function, "datetime"))
        self.s3 = Mock()
        patches.enter_context(patch.object(lambda_function, "s3_client", return_value=self.s3))
        self.upstream = patches.enter_context(
            patch.object(lambda_function, "urlopen", side_effect=self.open_upstream)
        )
        self.log = patches.enter_context(patch.object(lambda_function, "log_recommendation"))
        self.gemini_inputs = []
        self.weather_code = 0
        self.weather_error = None

    def open_upstream(self, request, *, timeout):
        if isinstance(request, str):
            url = urlsplit(request)
            self.assertEqual((url.hostname, url.path), ("api.open-meteo.com", "/v1/forecast"))
            self.assertEqual(parse_qs(url.query), {
                "latitude": [str(CENTER["latitude"])],
                "longitude": [str(CENTER["longitude"])],
                "current": ["weather_code"],
            })
            if self.weather_error is not None:
                raise self.weather_error
            return io.StringIO(json.dumps({"current": {"weather_code": self.weather_code}}))

        self.assertEqual(urlsplit(request.full_url).hostname, "generativelanguage.googleapis.com")
        body = json.loads(request.data)
        gemini_input = json.loads(body["contents"][0]["parts"][0]["text"])
        self.gemini_inputs.append(gemini_input)
        recommendations = [
            {"placeID": candidate["placeID"], **RECOMMENDATION}
            for candidate in gemini_input["candidates"]
        ]
        response = io.StringIO(json.dumps({"candidates": [{
            "finishReason": "STOP",
            "content": {"parts": [{"text": json.dumps({"recommendations": recommendations})}]},
        }]}))
        response.status = 200
        return response

    def search(self, local_time, data, *, mode="conditions", **fields):
        self.s3.reset_mock()
        self.upstream.reset_mock()
        self.log.reset_mock()
        self.gemini_inputs.clear()
        utc_time = datetime.fromisoformat(f"{local_time}+09:00").astimezone(timezone.utc)
        self.clock.now.side_effect = utc_time.astimezone
        self.s3.get_object.return_value = {"Body": io.StringIO(json.dumps(data))}

        request = {"mode": mode, "center": CENTER, **fields}
        result = lambda_function.lambda_handler({"body": json.dumps(request)}, None)

        self.assertEqual(result["statusCode"], 200, result["body"])
        self.s3.get_object.assert_called_once_with(Bucket="test-places", Key="demo/seongsu.json")
        return json.loads(result["body"])["places"]

    def assert_recommendations(self, places, expected_ids):
        self.assertEqual([p["id"] for p in places], expected_ids)
        self.assertTrue(all(p["recommendation"] == RECOMMENDATION for p in places))
        self.assertEqual(self.upstream.call_count, 2)
        self.assertEqual(len(self.gemini_inputs), 1)
        candidates = self.gemini_inputs[0]["candidates"]
        self.assertEqual([candidate["placeID"] for candidate in candidates], expected_ids)

    def test_event_start_and_end_dates_are_inclusive_in_seoul(self):
        venue = place("the-seoul-lightium", "더서울라이티움", hoursSource="eventSchedule")
        event = {
            "placeID": venue["id"],
            "title": "해리포터 호그와트 특별전",
            "startsOn": "2026-12-17",
            "endsOn": "2027-06-20",
            "dailyHours": {"opensAt": "10:00", "closesAt": "19:00", "lastEntryAt": "18:00"},
        }
        data = {"places": [venue], "events": [event]}
        for day, included in (
            ("2026-12-16", False),
            ("2026-12-17", True),
            ("2027-06-20", True),
            ("2027-06-21", False),
        ):
            with self.subTest(day=day):
                places = self.search(f"{day}T10:00", data, keyword="해리포터")
                if included:
                    self.assert_recommendations(places, [venue["id"]])
                    self.assertEqual(self.gemini_inputs[0]["candidates"][0]["activeEventTitles"],
                                     [event["title"]])
                    self.assertEqual(self.gemini_inputs[0]["searchTime"]["localTime"],
                                     f"{day}T10:00+09:00")
                else:
                    self.assertEqual(places, [])
                    self.upstream.assert_not_called()

    def test_event_opening_and_admission_cutoffs(self):
        venue = place("event-venue", "행사장", hoursSource="eventSchedule")
        examples = (
            ("기묘한 이야기 팝업", {"opensAt": "11:00", "closesAt": "21:00"},
             ("10:59:59", "11:00:00", "20:59:59", "21:00:00")),
            ("해리포터 특별전", {"opensAt": "10:00", "closesAt": "19:00", "lastEntryAt": "18:00"},
             ("09:59:59", "10:00:00", "17:59:59", "18:00:00")),
        )
        for title, hours, times in examples:
            data = {"places": [venue], "events": [{
                "placeID": venue["id"], "title": title,
                "startsOn": "2026-12-17", "endsOn": "2026-12-31", "dailyHours": hours,
            }]}
            for time, included in zip(times, (False, True, True, False)):
                with self.subTest(event=title, time=time):
                    places = self.search(f"2026-12-17T{time}", data, keyword=title)
                    if included:
                        self.assert_recommendations(places, [venue["id"]])
                    else:
                        self.assertEqual(places, [])
                        self.upstream.assert_not_called()

    def test_conditions_filter_known_opening_hours_and_keep_unknown_hours(self):
        restaurant = place("restaurant", "온기 식탁", details={"openingHoursByWeekday": {
            "sun": ["11:30~22:00"], "mon": [], "tue": ["11:30~22:00"],
        }})
        unknown = place("unknown-hours", "영업시간 미확인", latitude_offset=0.001)
        data = {"places": [restaurant, unknown]}
        for local_time, expected_ids in (
            ("2026-12-14T12:00", ["unknown-hours"]),
            ("2026-12-15T11:29:59", ["unknown-hours"]),
            ("2026-12-15T11:30", ["restaurant", "unknown-hours"]),
            ("2026-12-15T22:00", ["unknown-hours"]),
        ):
            with self.subTest(time=local_time):
                self.assert_recommendations(self.search(local_time, data), expected_ids)

        places = self.search("2026-12-15T22:00", data, mode="keyword", keyword="온기 식탁")
        self.assertEqual([p["id"] for p in places], ["restaurant"])
        self.upstream.assert_not_called()

    def test_rain_prioritizes_indoor_places_in_distance_order(self):
        self.weather_code = 61
        data = {"places": [
            place("outdoor", "실외 장소", indoorOutdoor="outdoor"),
            place("far-indoor", "먼 실내 장소", latitude_offset=0.003, indoorOutdoor="indoor"),
            place("mixed", "실내외 장소", latitude_offset=0.001, indoorOutdoor="mixed"),
            place("near-indoor", "가까운 실내 장소", latitude_offset=0.002, indoorOutdoor="indoor"),
        ]}
        places = self.search("2026-12-16T15:00", data)
        self.assert_recommendations(places, ["near-indoor", "far-indoor", "outdoor", "mixed"])
        self.assertEqual(self.gemini_inputs[0]["weather"], {"isRaining": True})
        self.assertEqual(self.gemini_inputs[0]["searchTime"]["weekday"], "수요일")

    def test_weather_failure_continues_with_distance_order(self):
        data = {"places": [
            place("indoor", "실내 장소", latitude_offset=0.001, indoorOutdoor="indoor"),
            place("outdoor", "실외 장소", indoorOutdoor="outdoor"),
        ]}
        for error in (TimeoutError(), HTTPError(lambda_function.WEATHER_FORECAST_URL, 503,
                                               "unavailable", {}, io.BytesIO())):
            with self.subTest(error=type(error).__name__):
                self.weather_error = error
                self.assert_recommendations(self.search("2026-12-16T15:00", data), ["outdoor", "indoor"])
                self.assertNotIn("weather", self.gemini_inputs[0])
                self.log.assert_any_call(None, "weather_unavailable")

    def test_empty_result_skips_weather_and_gemini(self):
        data = {"places": [place("priced", "유료 장소", details={"priceKRWPerPerson": 8000})]}
        places = self.search("2026-12-16T15:00", data, filters={"maxBudgetKRWPerPerson": 7999})

        self.assertEqual(places, [])
        self.upstream.assert_not_called()
