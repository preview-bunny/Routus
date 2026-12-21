import io
import json
import unittest
from contextlib import ExitStack
from datetime import datetime, timezone
from pathlib import Path
from urllib.error import HTTPError
from urllib.parse import parse_qs, urlsplit
from unittest.mock import Mock, patch

from backend import lambda_function


CENTER = {"latitude": 37.544628, "longitude": 127.055983}
GANGNAM_CENTER = {"latitude": 37.49795, "longitude": 127.02762}
DEMO_DATA_PATH = Path(__file__).resolve().parents[1] / "data" / "places.json"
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
            "GEMINI_API_KEY": "test-key",
            "KAKAO_REST_API_KEY": "test-route-key",
        }, clear=True))
        self.clock = patches.enter_context(patch.object(lambda_function, "datetime"))
        self.s3 = Mock()
        patches.enter_context(patch.object(lambda_function, "s3_client", return_value=self.s3))
        self.upstream = patches.enter_context(
            patch.object(lambda_function, "urlopen", side_effect=self.open_upstream)
        )
        self.log = patches.enter_context(patch.object(lambda_function, "log_recommendation"))
        patches.enter_context(patch.dict(lambda_function.walking_route_cache, clear=True))
        self.gemini_inputs = []
        self.gemini_statuses = []
        self.weather_code = 0
        self.weather_error = None
        self.walking_times = {}
        self.walking_longitudes = {}
        self.search_center = CENTER

    def open_upstream(self, request, *, timeout):
        if isinstance(request, str):
            url = urlsplit(request)
            self.assertEqual((url.hostname, url.path), ("api.open-meteo.com", "/v1/forecast"))
            self.assertEqual(parse_qs(url.query), {
                "latitude": [str(self.search_center["latitude"])],
                "longitude": [str(self.search_center["longitude"])],
                "current": ["weather_code"],
            })
            if self.weather_error is not None:
                raise self.weather_error
            return io.StringIO(json.dumps({"current": {"weather_code": self.weather_code}}))

        url = urlsplit(request.full_url)
        if url.hostname == "dapi.kakao.com":
            self.assertEqual(url.path, "/v2/routing/walk")
            self.assertEqual(request.get_header("Authorization"), "KakaoAK test-route-key")
            query = parse_qs(url.query)
            self.assertEqual(query["start_y"], [str(self.search_center["latitude"])])
            self.assertEqual(query["start_x"], [str(self.search_center["longitude"])])
            destination_latitude = float(query["end_y"][0])
            destination_longitude = self.walking_longitudes.get(destination_latitude, CENTER["longitude"])
            self.assertEqual(query["end_x"], [str(destination_longitude)])
            seconds = self.walking_times[destination_latitude]
            if isinstance(seconds, Exception):
                raise seconds
            return io.StringIO(json.dumps({
                "status": "OK", "route": {"properties": {"totalTime": seconds}},
            }))

        self.assertEqual(url.hostname, "generativelanguage.googleapis.com")
        body = json.loads(request.data)
        self.assertEqual(body["generationConfig"]["maxOutputTokens"], 4096)
        gemini_input = json.loads(body["contents"][0]["parts"][0]["text"])
        self.gemini_inputs.append(gemini_input)
        if self.gemini_statuses:
            status = self.gemini_statuses.pop(0)
            raise HTTPError(request.full_url, status, "unavailable", {}, io.BytesIO())
        recommendations = [
            {"placeID": candidate["placeID"], "reason": RECOMMENDATION["reason"],
             "activityName": candidate.get("plannedActivity", RECOMMENDATION["activityName"])}
            for candidate in gemini_input["candidates"]
        ]
        response = io.StringIO(json.dumps({"candidates": [{
            "finishReason": "STOP",
            "content": {"parts": [{"text": json.dumps({"recommendations": recommendations})}]},
        }]}))
        response.status = 200
        return response

    def invoke_search(self, local_time, data, *, mode="conditions", context=None, **fields):
        self.s3.reset_mock()
        self.upstream.reset_mock()
        self.log.reset_mock()
        self.gemini_inputs.clear()
        utc_time = datetime.fromisoformat(f"{local_time}+09:00").astimezone(timezone.utc)
        self.clock.now.side_effect = utc_time.astimezone
        self.s3.get_object.return_value = {"Body": io.StringIO(json.dumps(data))}

        request = {"mode": mode, "center": CENTER, **fields}
        self.search_center = request["center"]
        result = lambda_function.lambda_handler({"body": json.dumps(request)}, context)

        self.s3.get_object.assert_called_once_with(Bucket="test-places", Key="demo/places.json")
        return result

    def search(self, local_time, data, **fields):
        result = self.invoke_search(local_time, data, **fields)
        self.assertEqual(result["statusCode"], 200, result["body"])
        return json.loads(result["body"])["places"]

    def logged_stages(self):
        return {
            entry.kwargs["stage"]: entry.kwargs
            for entry in self.log.call_args_list
            if entry.args[1] == "search_stage"
        }

    def assert_recommendations(self, places, expected_ids):
        self.assertEqual([p["id"] for p in places], expected_ids)
        self.assertTrue(all(p["recommendation"] == RECOMMENDATION for p in places))
        self.assertEqual(self.upstream.call_count, 2)
        self.assertEqual(len(self.gemini_inputs), 1)
        candidates = self.gemini_inputs[0]["candidates"]
        self.assertEqual([candidate["placeID"] for candidate in candidates], expected_ids)

    def test_suggested_keywords_use_tags_and_categories_instead_of_place_names(self):
        data = {"places": [
            place("featured", "온기 식탁", category="음식점", searchTags={"food_pick": "대표 솥밥"}),
            place("untagged", "동네 맛집", category="음식점"),
            place("wrong-category", "간식 카페", category="카페", searchTags={"food_pick": "대표 간식"}),
            place("games", "보드게임 카페", category="카페", indoorOutdoor="indoor",
                  searchTags={"indoor_activity": "보드게임", "date_spot": "협력 게임"}),
            place("plain-cafe", "실내놀거리 카페", category="카페", indoorOutdoor="indoor"),
            place("outdoor", "야외 체험", indoorOutdoor="outdoor", searchTags={"indoor_activity": "퍼즐"}),
            place("dinner", "저녁 식탁", category="음식점", searchTags={"date_spot": "2인 코스"}),
            place("text", "성수 데이트 안내"),
        ]}
        for keyword, expected_ids in (
            ("맛집", ["featured"]), ("  맛집  ", ["featured"]),
            ("데이트", ["games", "dinner"]), ("실내놀거리", ["games"]),
            ("실내   놀거리", ["games"]), ("성수 데이트", ["text"]),
            ("카페", ["wrong-category", "games", "plain-cafe"]),
        ):
            with self.subTest(keyword=keyword):
                results = self.search("2026-12-16T15:00", data, mode="keyword", keyword=keyword)
                self.assertEqual([result["id"] for result in results], expected_ids)
                self.assertTrue(all("searchTags" not in result for result in results))
                self.upstream.assert_not_called()

    def test_demo_suggested_keywords_return_expected_places_at_seongsu_station(self):
        data = json.loads(DEMO_DATA_PATH.read_text(encoding="utf-8"))
        filters = {"maxDistanceMeters": 500}
        for label, typed, count, included, excluded in (
            ("맛집", " 맛집 ", 18, "mock-seongsu-restaurant-001", "mock-seongsu-restaurant-002"),
            ("데이트", " 데이트 ", 98, "mock-seongsu-gallery-001", "mock-seongsu-cafe-001"),
            ("실내놀거리", "실내 놀거리", 48, "mock-seongsu-cafe-004", "mock-seongsu-cafe-001"),
        ):
            with self.subTest(label=label):
                selected = self.search("2026-12-16T15:00", data, mode="keyword", keyword=label, filters=filters)
                entered = self.search("2026-12-16T15:00", data, mode="keyword", keyword=typed, filters=filters)
                identifiers = [result["id"] for result in selected]
                self.assertEqual(entered, selected)
                self.assertEqual(len(identifiers), count)
                self.assertIn(included, identifiers)
                self.assertNotIn(excluded, identifiers)
                self.upstream.assert_not_called()

    def test_nearby_returns_at_most_twenty_closest_places_within_radius(self):
        for count in (0, 7, 20, 21):
            with self.subTest(count=count):
                data = {"places": [
                    place("outside", "반경 밖", latitude_offset=0.005),
                    *(place(str(i), f"장소 {i}", latitude_offset=i * 0.0001)
                      for i in reversed(range(count))),
                ]}
                nearby = self.search("2026-12-18T15:00", data, mode="nearby")
                self.assertEqual(
                    [result["id"] for result in nearby],
                    [str(i) for i in range(min(count, 20))],
                )

    def test_demo_searches_stay_within_the_selected_station(self):
        data = json.loads(DEMO_DATA_PATH.read_text(encoding="utf-8"))
        places_by_id = {place["id"]: place for place in data["places"]}
        for center, area_id, cafe_count in (
            (CENTER, "seongsu", 50),
            (GANGNAM_CENTER, "gangnam", 5),
        ):
            with self.subTest(area=area_id):
                nearby = self.search("2026-12-18T15:00", data, mode="nearby", center=center)
                cafes = self.search(
                    "2026-12-18T15:00", data, mode="keyword", center=center,
                    keyword="카페", filters={"maxDistanceMeters": 500},
                )
                self.assertEqual(len(nearby), 20)
                self.assertEqual(len(cafes), cafe_count)
                self.assertTrue(all(places_by_id[result["id"]]["areaId"] == area_id
                                    for result in nearby + cafes))
                self.assertTrue(all(result["distanceMeters"] <= 500 for result in nearby + cafes))
                self.upstream.assert_not_called()

    def test_gangnam_thirty_minutes_uses_gangnam_as_the_walking_origin(self):
        data = json.loads(DEMO_DATA_PATH.read_text(encoding="utf-8"))
        cafe = next(place for place in data["places"] if place["id"] == "mock-gangnam-cafe-001")
        latitude = cafe["latitude"]
        self.walking_longitudes[latitude] = cafe["longitude"]
        for seconds, expected_ids in ((900, [cafe["id"]]), (901, [])):
            with self.subTest(walking_seconds=seconds):
                self.walking_times[latitude] = seconds
                lambda_function.walking_route_cache.clear()
                places = self.search(
                    "2026-12-18T15:00", data, center=GANGNAM_CENTER, keyword=cafe["name"],
                    filters={"maxDistanceMeters": 500},
                    recommendationPreferences={"availableTime": "30_minutes"},
                )
                self.assertEqual([place["id"] for place in places], expected_ids)
                self.assertEqual(bool(self.gemini_inputs), bool(expected_ids))

    def test_suggested_keyword_filters_only_apply_to_keyword_search(self):
        data = {"places": [
            place("literal", "데이트 전시장"),
            place("tagged", "온기 전시장", searchTags={"date_spot": "함께 전시 관람"}),
        ]}
        places = self.search("2026-12-16T15:00", data, keyword="데이트")
        self.assert_recommendations(places, ["literal"])
        nearby = self.search("2026-12-16T15:00", data, mode="nearby")
        self.assertEqual([result["id"] for result in nearby], ["literal", "tagged"])
        self.upstream.assert_not_called()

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
                self.assertEqual(self.logged_stages()["weather"]["status"], "unavailable")

    def test_empty_result_skips_weather_and_gemini(self):
        data = {"places": [place("priced", "유료 장소", details={"priceKRWPerPerson": 8000})]}
        result = self.invoke_search("2026-12-16T15:00", data, filters={"maxBudgetKRWPerPerson": 7999})

        self.assertEqual(result["statusCode"], 200)
        self.assertEqual(json.loads(result["body"]), {"places": []})
        self.upstream.assert_not_called()
        self.assertEqual(list(self.logged_stages()), ["s3"])
        self.log.assert_any_call(None, "empty_result", httpStatus=200, placeCount=0,
                                 emptyReason="no_matching_places")

    def test_time_includes_walking_and_only_passes_the_fitting_activity(self):
        short = {"name": "전시 일부 관람", "type": "culture", "durationMinutes": 20}
        long = {"name": "문화 체험", "type": "culture", "durationMinutes": 25}
        extended = {"name": "긴 체험", "type": "culture", "durationMinutes": 130}
        exact = place("exact", "합계 30분", latitude_offset=0.001, activities=[long, short])
        over = place("over", "합계 30분 1초", latitude_offset=0.002, activities=[short])
        unavailable = place("unavailable", "도보 시간 미확인", latitude_offset=0.003, activities=[short])
        no_duration = place("unknown-duration", "활동 시간 미확인", latitude_offset=0.004)
        all_day = place("long", "120분이 넘는 활동", latitude_offset=0.005, activities=[extended])
        self.walking_times = {
            exact["latitude"]: 600, over["latitude"]: 601, unavailable["latitude"]: TimeoutError(),
            all_day["latitude"]: 600,
        }
        data = {"places": [exact, over, unavailable, no_duration, all_day]}
        for time_choice, expected, calls in (
            ("30_minutes", ["exact"], 5),
            ("two_hours_or_more", ["exact", "over", "long"], 4),
        ):
            with self.subTest(time=time_choice):
                places = self.search("2026-12-16T15:00", data, recommendationPreferences={
                    "availableTime": time_choice, "activityTypes": ["culture"],
                })
                self.assertEqual([p["id"] for p in places], expected)
                self.assertEqual(self.upstream.call_count, calls)
                self.assertEqual(len(self.gemini_inputs[0]["candidates"]), len(expected))
                name = short["name"] if time_choice == "30_minutes" else long["name"]
                self.assertEqual(places[0]["recommendation"]["activityName"], name)
                duration = 1200 if time_choice == "30_minutes" else 1500
                self.assertEqual(places[0]["recommendation"]["estimatedDurationSeconds"], duration)

    def test_activity_preference_keeps_alternatives_and_yields_to_rain(self):
        culture = {"name": "관람", "type": "culture", "durationMinutes": 20}
        walk = {"name": "산책", "type": "walk", "durationMinutes": 20}
        data = {"places": [
            place("outdoor", "야외 산책로", indoorOutdoor="outdoor", activities=[walk]),
            place("indoor", "실내 전시관", latitude_offset=0.001, indoorOutdoor="indoor",
                  activities=[culture]),
        ]}
        for weather, expected in ((0, ["outdoor", "indoor"]), (61, ["indoor", "outdoor"])):
            with self.subTest(weather=weather):
                self.weather_code = weather
                places = self.search("2026-12-16T15:00", data, recommendationPreferences={
                    "activityTypes": ["walk", "rest"],
                })
                self.assert_recommendations(places, expected)
                self.assertEqual(self.gemini_inputs[0]["preferredActivityTypes"], ["rest", "walk"])

    def test_time_limits_the_number_of_ranked_walking_route_lookups(self):
        activity = {"name": "관람", "type": "culture", "durationMinutes": 15}
        data = {"places": [
            place(str(index), "전시장", latitude_offset=index * 0.001, activities=[activity])
            for index in (3, 1, 2)
        ]}
        self.walking_times = {p["latitude"]: 300 for p in data["places"] if p["id"] != "3"}
        with patch.object(lambda_function, "WALKING_ROUTE_LIMIT", 2):
            result = self.invoke_search("2026-12-16T15:00", data, recommendationPreferences={
                "availableTime": "one_hour",
            })
        self.assertEqual(result["statusCode"], 200)
        body = json.loads(result["body"])
        self.assertEqual([p["id"] for p in body["places"]], ["1", "2"])
        self.assertNotIn("searchStatus", body)
        self.assertEqual(self.upstream.call_count, 4)
        stages = self.logged_stages()
        self.assertEqual(list(stages), ["s3", "weather", "kakao_walking", "gemini"])
        for stage, expected_in, expected_out in (
            ("s3", None, 3), ("weather", 3, 3), ("kakao_walking", 3, 2), ("gemini", 2, 2),
        ):
            with self.subTest(stage=stage):
                self.assertEqual(stages[stage]["candidateCountIn"], expected_in)
                self.assertEqual(stages[stage]["candidateCountOut"], expected_out)
                self.assertGreaterEqual(stages[stage]["elapsedMs"], 0)
        self.assertEqual(stages["kakao_walking"]["notEvaluatedCount"], 1)
        self.assertEqual(stages["kakao_walking"]["routeFailedCount"], 0)

    def test_walking_time_is_reused_until_five_minutes_after_lookup(self):
        activity = {"name": "전시 관람", "type": "culture", "durationMinutes": 20}
        venue = place("venue", "전시장", latitude_offset=0.001, activities=[activity])
        self.walking_times[venue["latitude"]] = 300
        with patch.object(lambda_function, "monotonic") as clock:
            for now, expected_calls, expected_hits in ((1000, 1, 0), (1299, 0, 1), (1300, 1, 0)):
                with self.subTest(now=now):
                    clock.return_value = now
                    places = self.search("2026-12-16T15:00", {"places": [venue]},
                                         recommendationPreferences={"availableTime": "30_minutes"})
                    self.assertEqual([item["id"] for item in places], ["venue"])
                    walking = self.logged_stages()["kakao_walking"]
                    self.assertEqual(walking["kakaoRequestCount"], expected_calls)
                    self.assertEqual(walking["routeCacheHitCount"], expected_hits)
                    self.assertEqual(walking["routeResolvedCount"], 1)
                    self.assertEqual(self.upstream.call_count, 2 + expected_calls)

    def test_walking_time_is_looked_up_when_either_endpoint_changes(self):
        activity = {"name": "전시 관람", "type": "culture", "durationMinutes": 20}
        for offset, center in (
            (0.001, CENTER),
            (0.001, {**CENTER, "latitude": CENTER["latitude"] + 0.0001}),
            (0.002, CENTER),
        ):
            with self.subTest(offset=offset, center=center):
                venue = place("venue", "전시장", latitude_offset=offset, activities=[activity])
                self.walking_times[venue["latitude"]] = 300
                self.search("2026-12-16T15:00", {"places": [venue]}, center=center,
                            recommendationPreferences={"availableTime": "30_minutes"})
                walking = self.logged_stages()["kakao_walking"]
                self.assertEqual(walking["kakaoRequestCount"], 1)
                self.assertEqual(walking["routeCacheHitCount"], 0)
                self.assertEqual(self.upstream.call_count, 3)

    def test_failed_walking_time_is_requested_again_and_success_is_reused(self):
        activity = {"name": "전시 관람", "type": "culture", "durationMinutes": 20}
        venue = place("venue", "전시장", latitude_offset=0.001, activities=[activity])
        for route_response, expected_status, expected_calls in ((TimeoutError(), 503, 1), (300, 200, 1),
                                                               (TimeoutError(), 200, 0)):
            with self.subTest(status=expected_status, calls=expected_calls):
                self.walking_times[venue["latitude"]] = route_response
                result = self.invoke_search("2026-12-16T15:00", {"places": [venue]},
                                            recommendationPreferences={"availableTime": "30_minutes"})
                self.assertEqual(result["statusCode"], expected_status)
                walking = self.logged_stages()["kakao_walking"]
                self.assertEqual(walking["kakaoRequestCount"], expected_calls)
                self.assertEqual(walking["routeFailedCount"], int(expected_status == 503))
                self.assertEqual(self.upstream.call_count, 1 + expected_calls + int(expected_status == 200))

    def test_cached_walking_times_preserve_the_inclusive_thirty_minute_boundary(self):
        activity = {"name": "전시 관람", "type": "culture", "durationMinutes": 20}
        exact = place("exact", "전시장", latitude_offset=0.001, activities=[activity])
        over = place("over", "전시장", latitude_offset=0.002, activities=[activity])
        self.walking_times = {exact["latitude"]: 600, over["latitude"]: 601}
        for expected_calls in (2, 0):
            with self.subTest(calls=expected_calls):
                places = self.search("2026-12-16T15:00", {"places": [exact, over]},
                                     recommendationPreferences={"availableTime": "30_minutes"})
                self.assertEqual([item["id"] for item in places], ["exact"])
                walking = self.logged_stages()["kakao_walking"]
                self.assertEqual(walking["overTimeCount"], 1)
                self.assertEqual(walking["kakaoRequestCount"], expected_calls)
                self.assertEqual(walking["routeCacheHitCount"], 2 - expected_calls)

    def test_compact_gemini_input_keeps_all_twenty_recommendations(self):
        activity = {"name": "전시 관람", "type": "culture", "durationMinutes": 20}
        candidates = [place(
            f"venue-{index}", "전시장", latitude_offset=index * 0.0001,
            activities=[activity], details={"priceKRWPerPerson": 8000}, indoorOutdoor="indoor",
        ) for index in range(23)]
        self.walking_times = {candidate["latitude"]: 300 for candidate in candidates[1:]}
        self.weather_code = 61

        results = self.search(
            "2026-12-16T15:00", {"places": candidates},
            recommendationPreferences={"availableTime": "30_minutes", "activityTypes": ["culture"]},
        )

        expected_ids = [f"venue-{index}" for index in range(20)]
        self.assertEqual([result["id"] for result in results], expected_ids)
        self.assertEqual(len(self.gemini_inputs), 1)
        gemini_input = self.gemini_inputs[0]
        self.assertEqual([candidate["placeID"] for candidate in gemini_input["candidates"]], expected_ids)
        self.assertEqual(gemini_input["candidates"][0], {
            "placeID": "venue-0", "name": "전시장", "category": "전시장",
            "plannedActivity": "전시 관람", "isIndoor": True,
        })
        for result in results:
            self.assertEqual(result["recommendation"], {
                **RECOMMENDATION, "estimatedDurationSeconds": 1200,
            })
            self.assertEqual(result["details"]["priceKRWPerPerson"], 8000)
            self.assertIn("distanceMeters", result)

        gemini_request = json.loads(self.upstream.call_args.args[0].data)
        prompt = gemini_request["systemInstruction"]["parts"][0]["text"]
        self.assertIn("핵심 이유 한 문장, 40자 이내", prompt)

    def test_empty_time_results_distinguish_unavailable_routes_from_over_limit(self):
        activity = {"name": "관람", "type": "culture", "durationMinutes": 20}
        near = place("near", "전시장", latitude_offset=0.001, activities=[activity])
        far = place("far", "다른 전시장", latitude_offset=0.002, activities=[activity])
        for times, limit, reason, status, failed, over_time, skipped in (
            ((601, 602), 2, "no_places_within_available_time", 200, 0, 2, 0),
            ((TimeoutError(), TimeoutError()), 2, "walking_lookup_failed", 503, 2, 0, 0),
            ((601, TimeoutError()), 2, "walking_lookup_incomplete", 503, 1, 1, 0),
            ((601,), 1, "walking_lookup_incomplete", 200, 0, 1, 1),
            ((TimeoutError(),), 1, "walking_lookup_failed", 503, 1, 0, 1),
        ):
            with self.subTest(status=status, failed=failed, skipped=skipped):
                lambda_function.walking_route_cache.clear()
                self.walking_times = dict(zip((near["latitude"], far["latitude"]), times))
                with patch.object(lambda_function, "WALKING_ROUTE_LIMIT", limit):
                    result = self.invoke_search(
                        "2026-12-16T15:00", {"places": [near, far]},
                        recommendationPreferences={"availableTime": "30_minutes"},
                    )

                self.assertEqual(result["statusCode"], status)
                body = json.loads(result["body"])
                if failed:
                    self.assertEqual(body["error"]["code"], "walking_route_unavailable")
                    self.assertNotIn("places", body)
                elif skipped:
                    self.assertEqual(body, {
                        "places": [], "searchStatus": "walking_evaluation_incomplete",
                    })
                else:
                    self.assertEqual(body, {"places": []})
                walking = self.logged_stages()["kakao_walking"]
                self.assertEqual(walking["routeFailedCount"], failed)
                self.assertEqual(walking["overTimeCount"], over_time)
                self.assertEqual(walking["notEvaluatedCount"], skipped)
                self.assertEqual(walking["candidateCountOut"], 0)
                self.assertNotIn("gemini", self.logged_stages())
                self.log.assert_any_call(None, "empty_result", httpStatus=status, placeCount=0,
                                         emptyReason=reason)

    def test_gemini_retries_one_503_only_when_time_remains(self):
        data = {"places": [place("venue", "전시장")]}
        for statuses, lambda_ms, first_call_seconds, expected_http, attempts, skipped in (
            ([503], 25_000, 2, 200, 2, False),
            ([503, 503], 25_000, 2, 200, 2, False),
            ([503, 429], 25_000, 2, 502, 2, False),
            ([503], 7_000, 1, 502, 1, True),
            ([503], 25_000, 7, 502, 1, True),
            ([429], 25_000, 1, 502, 1, False),
        ):
            with self.subTest(statuses=statuses, lambda_ms=lambda_ms, seconds=first_call_seconds):
                self.gemini_statuses = list(statuses)
                context = Mock(aws_request_id="test-request")
                context.get_remaining_time_in_millis.return_value = lambda_ms
                now = 100.0
                timeouts = []
                requests = []

                def advance(seconds):
                    nonlocal now
                    now += seconds

                def upstream(request, *, timeout):
                    if not isinstance(request, str):
                        requests.append(request.data)
                        timeouts.append(timeout)
                        if len(timeouts) == 1:
                            advance(first_call_seconds)
                    return self.open_upstream(request, timeout=timeout)

                self.upstream.side_effect = upstream
                with (
                    patch.object(lambda_function, "monotonic", side_effect=lambda: now),
                    patch.object(lambda_function, "sleep", side_effect=advance) as sleep,
                ):
                    result = self.invoke_search("2026-12-16T15:00", data, context=context)

                self.assertEqual(result["statusCode"], expected_http)
                self.assertEqual(len(requests), attempts)
                self.assertEqual(self.upstream.call_count, attempts + 1)
                self.assertEqual(timeouts[0], min(12, lambda_ms / 1000 - 1))
                logged = {entry.args[1] for entry in self.log.call_args_list}
                self.assertEqual("gemini_retry_skipped" in logged, skipped)
                if attempts == 2:
                    self.assertEqual(requests[0], requests[1])
                    self.assertEqual(timeouts[1], timeouts[0] - first_call_seconds - 0.5)
                    sleep.assert_called_once_with(0.5)
                    self.assertIn("gemini_retry", logged)
                else:
                    sleep.assert_not_called()
                body = json.loads(result["body"])
                if statuses == [503, 503]:
                    self.assertEqual(body["recommendationStatus"], "unavailable")
                    self.assertEqual([p["id"] for p in body["places"]], ["venue"])
                    self.assertNotIn("recommendation", body["places"][0])
                    self.log.assert_any_call(context, "recommendation_fallback", httpStatus=200, placeCount=1)
                elif expected_http == 200:
                    self.assertNotIn("recommendationStatus", body)
                    self.assertEqual(body["places"][0]["recommendation"], RECOMMENDATION)
                    self.log.assert_any_call(
                        context, "gemini_http_response", attempt=2, geminiResponseID=None,
                        httpStatus=200, finishReason="STOP", placeCount=1,
                    )
                else:
                    self.assertEqual(body["error"]["code"], "recommendation_unavailable")

    def test_fallback_keeps_filtered_places_in_order_and_omits_internal_data(self):
        activity = {"name": "전시 관람", "type": "culture", "durationMinutes": 20}
        near = place("near", "가까운 전시", activities=[activity], indoorOutdoor="indoor")
        far = place("far", "먼 전시", latitude_offset=0.001, activities=[activity])
        over = place("over", "시간 초과", latitude_offset=0.002, activities=[activity])
        self.walking_times = {far["latitude"]: 300, over["latitude"]: 700}
        self.gemini_statuses = [503, 503]
        with patch.object(lambda_function, "sleep"):
            result = self.invoke_search(
                "2026-12-16T15:00", {"places": [over, far, near]},
                recommendationPreferences={"availableTime": "30_minutes"},
            )

        self.assertEqual(result["statusCode"], 200)
        body = json.loads(result["body"])
        self.assertEqual(body["recommendationStatus"], "unavailable")
        self.assertEqual([p["id"] for p in body["places"]], ["near", "far"])
        for candidate in body["places"]:
            self.assertTrue({"recommendation", "activities", "indoorOutdoor"}.isdisjoint(candidate))
