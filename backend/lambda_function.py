import json
import logging
import os
import re
from contextlib import closing
from datetime import date, datetime
from functools import lru_cache
from http.client import HTTPException
from math import asin, cos, radians, sin, sqrt
from urllib.error import HTTPError, URLError
from urllib.parse import urlencode
from urllib.request import Request, urlopen
from zoneinfo import ZoneInfo

import boto3
from botocore.config import Config
from botocore.exceptions import BotoCoreError, ClientError

LOGGER = logging.getLogger(__name__)
EARTH_RADIUS_METERS = 6_371_008.8
DEFAULT_NEARBY_RADIUS_METERS = 500
DEFAULT_PLACES_S3_KEY = "demo/seongsu.json"
WEATHER_FORECAST_URL = "https://api.open-meteo.com/v1/forecast"
WEATHER_TIMEOUT_SECONDS = 2
RAIN_WEATHER_CODES = frozenset({51, 53, 55, 56, 57, 61, 63, 65, 66, 67, 80, 81, 82})
OTHER_WEATHER_CODES = frozenset({0, 1, 2, 3, 45, 48, 71, 73, 75, 77, 85, 86, 95, 96, 99})
INDOOR_CATEGORIES = frozenset({"카페", "서점", "영화관", "박물관", "미술관"})
MAX_RECOMMENDATION_CANDIDATES = 20
SEOUL_TIME_ZONE = ZoneInfo("Asia/Seoul")
KOREAN_WEEKDAYS = ("월요일", "화요일", "수요일", "목요일", "금요일", "토요일", "일요일")
WEEKDAY_KEYS = ("mon", "tue", "wed", "thu", "fri", "sat", "sun")
MINUTES_PER_DAY = 24 * 60
OPENING_HOURS_RANGE = re.compile(
    r"([01][0-9]|2[0-3]):([0-5][0-9])\s*[~～–-]\s*([01][0-9]|2[0-4]):([0-5][0-9])"
)
EVENT_CLOCK_TIME = re.compile(r"(?:[01][0-9]|2[0-3]):[0-5][0-9]|24:00")
GEMINI_MODEL = "gemini-3.5-flash-lite"
GEMINI_GENERATE_CONTENT_URL = (
    f"https://generativelanguage.googleapis.com/v1beta/models/{GEMINI_MODEL}:generateContent"
)
GEMINI_TIMEOUT_SECONDS = 12

RECOMMENDATION_SCHEMA = {
    "type": "object",
    "properties": {
        "recommendations": {
            "type": "array",
            "items": {
                "type": "object",
                "properties": {
                    "placeID": {"type": "string"},
                    "activityName": {"type": "string"},
                    "reason": {"type": "string"},
                },
                "required": ["placeID", "activityName", "reason"],
                "additionalProperties": False,
            },
        },
    },
    "required": ["recommendations"],
    "additionalProperties": False,
}


@lru_cache(maxsize=1)
def s3_client():
    return boto3.client("s3", config=Config(
        connect_timeout=2,
        read_timeout=3,
        retries={"total_max_attempts": 1},
    ))


def is_valid_coordinate(latitude, longitude):
    return (
        type(latitude) in (int, float) and -90 <= latitude <= 90
        and type(longitude) in (int, float) and -180 <= longitude <= 180
    )


def load_place_data():
    bucket = os.getenv("PLACES_S3_BUCKET", "").strip()
    key = os.getenv("PLACES_S3_KEY", DEFAULT_PLACES_S3_KEY).strip()
    if not bucket or not key:
        raise ValueError("PLACES_S3_BUCKET 또는 PLACES_S3_KEY 설정을 확인해 주세요.")

    result = s3_client().get_object(Bucket=bucket, Key=key)
    with closing(result["Body"]) as body:
        data = json.load(body)

    if not isinstance(data, dict) or not isinstance(data.get("places"), list):
        raise ValueError("장소 데이터에 places 배열이 필요합니다.")

    places = []
    place_ids = set()
    for index, place in enumerate(data["places"]):
        if not isinstance(place, dict) or not all(
            isinstance(place.get(field), str) and place[field].strip()
            for field in ("id", "name", "category")
        ):
            raise ValueError(f"places[{index}]의 ID, 이름, 카테고리를 확인해 주세요.")
        if place["id"] in place_ids:
            raise ValueError(f"places[{index}]의 ID가 중복되었습니다.")

        latitude, longitude = place.get("latitude"), place.get("longitude")
        if not is_valid_coordinate(latitude, longitude):
            raise ValueError(f"places[{index}]의 좌표를 확인해 주세요.")
        details = place.get("details")
        if details is not None and not isinstance(details, dict):
            raise ValueError(f"places[{index}]의 상세 정보를 확인해 주세요.")

        place_ids.add(place["id"])
        places.append({
            field: place[field]
            for field in (
                "id", "name", "category", "latitude", "longitude", "details", "indoorOutdoor",
                "hoursSource",
            )
            if field in place
        })
    return places, data.get("events")


def event_time_in_minutes(value):
    """시각을 자정 기준 분으로 변환하고 형식이 잘못되면 None을 반환합니다."""
    if not isinstance(value, str) or not EVENT_CLOCK_TIME.fullmatch(value):
        return None
    hour, minute = map(int, value.split(":"))
    return hour * 60 + minute


def event_accepts_visitors(daily_hours, search_minute):
    """당일 관람시간이 확인되면 개장부터 입장 마감 전까지 허용합니다."""
    if not isinstance(daily_hours, dict):
        return True
    opens_at = event_time_in_minutes(daily_hours.get("opensAt"))
    closes_at = event_time_in_minutes(daily_hours.get("closesAt"))
    if opens_at is None or closes_at is None or opens_at >= closes_at:
        return True

    last_entry = event_time_in_minutes(daily_hours.get("lastEntryAt"))
    if last_entry is not None and opens_at <= last_entry < closes_at:
        closes_at = last_entry
    return opens_at <= search_minute < closes_at


def event_titles_for_time(events, requested_at):
    """기간이 확인된 행사 장소와 서울 기준으로 지금 입장 가능한 행사 제목을 반환합니다."""
    scheduled_place_ids = set()
    active_titles = {}
    if not isinstance(events, list):
        return scheduled_place_ids, active_titles

    search_date = requested_at.date()
    search_minute = requested_at.hour * 60 + requested_at.minute
    for event in events:
        if not isinstance(event, dict):
            continue
        place_id, title = event.get("placeID"), event.get("title")
        if not isinstance(place_id, str) or not place_id.strip():
            continue
        if not isinstance(title, str) or not title.strip():
            continue
        try:
            starts_on = date.fromisoformat(event.get("startsOn"))
            ends_on = date.fromisoformat(event.get("endsOn"))
        except (TypeError, ValueError):
            continue
        if starts_on > ends_on:
            continue

        scheduled_place_ids.add(place_id)
        if (
            starts_on <= search_date <= ends_on
            and event_accepts_visitors(event.get("dailyHours"), search_minute)
        ):
            active_titles.setdefault(place_id, []).append(title)

    return scheduled_place_ids, active_titles


def response(status_code, content):
    return {
        "statusCode": status_code,
        "headers": {"content-type": "application/json"},
        "body": json.dumps(content, ensure_ascii=False),
    }


def distance_meters(origin_latitude, origin_longitude, latitude, longitude):
    """지구 표면에서 두 좌표 사이의 최단 거리를 미터로 계산합니다."""
    origin_latitude_radians = radians(origin_latitude)
    latitude_radians = radians(latitude)
    latitude_delta = latitude_radians - origin_latitude_radians
    longitude_delta = radians(longitude - origin_longitude)
    haversine = (
        sin(latitude_delta / 2) ** 2
        + cos(origin_latitude_radians) * cos(latitude_radians)
        * sin(longitude_delta / 2) ** 2
    )
    return 2 * EARTH_RADIUS_METERS * asin(sqrt(min(1.0, haversine)))


def opening_periods(hours):
    """시간 범위들을 분 단위로 바꾸고 판정할 수 없으면 None을 반환합니다."""
    if not isinstance(hours, list):
        return None

    periods = []
    for hours_range in hours:
        if not isinstance(hours_range, str):
            return None
        match = OPENING_HOURS_RANGE.fullmatch(hours_range.strip())
        if match is None:
            return None

        start_hour, start_minute, end_hour, end_minute = map(int, match.groups())
        start = start_hour * 60 + start_minute
        end = end_hour * 60 + end_minute
        if end > MINUTES_PER_DAY or start == end:
            return None
        if end < start:
            end += MINUTES_PER_DAY
        periods.append((start, end))
    return periods


def is_confirmed_closed(place, requested_at):
    """서울 기준 오늘과 전날 일정을 확인해 영업하지 않는 경우만 판정합니다."""
    details = place.get("details") or {}
    schedule = details.get("openingHoursByWeekday")
    weekday = requested_at.weekday()
    if isinstance(schedule, dict):
        # 예: {"mon": ["08:00~20:00"], "tue": []}. 빈 배열은 휴무, 누락은 미확인입니다.
        today = opening_periods(schedule.get(WEEKDAY_KEYS[weekday]))
        yesterday = opening_periods(schedule.get(WEEKDAY_KEYS[weekday - 1]))
    else:
        opening_hours_text = details.get("openingHoursText")
        if not isinstance(opening_hours_text, str):
            return False
        opening_hours_text = opening_hours_text.strip()
        if not opening_hours_text.startswith("매일 "):
            return False
        today = yesterday = opening_periods([opening_hours_text.removeprefix("매일 ")])

    if today is None or yesterday is None:
        return False

    minute = requested_at.hour * 60 + requested_at.minute
    return not (
        any(start <= minute < end for start, end in today)
        or any(minute + MINUTES_PER_DAY < end for _, end in yesterday)
    )


def get_rain_status(latitude, longitude):
    """현재 비 여부를 한 번 조회하고 확인할 수 없으면 None을 반환합니다."""
    query = urlencode({
        "latitude": latitude,
        "longitude": longitude,
        "current": "weather_code",
    })
    try:
        with urlopen(f"{WEATHER_FORECAST_URL}?{query}", timeout=WEATHER_TIMEOUT_SECONDS) as upstream:
            weather_code = json.load(upstream)["current"]["weather_code"]
    except HTTPError as error:
        if error.fp is not None:
            error.close()
        return None
    except (HTTPException, OSError, ValueError, KeyError, TypeError):
        return None

    if type(weather_code) is int:
        if weather_code in RAIN_WEATHER_CODES:
            return True
        if weather_code in OTHER_WEATHER_CODES:
            return False
    return None


def is_indoor(place):
    """장소에 명시된 실내·실외 구분을 우선 적용합니다."""
    setting = place.get("indoorOutdoor") or (place.get("details") or {}).get("indoorOutdoor")
    if isinstance(setting, str) and setting.strip():
        return setting.strip().casefold() in ("indoor", "실내")
    return place["category"].strip() in INDOOR_CATEGORIES


class RecommendationError(Exception):
    pass


def log_recommendation(context, result, **metadata):
    print(json.dumps({
        "event": "place_recommendation",
        "lambdaRequestID": getattr(context, "aws_request_id", None),
        "result": result,
        **metadata,
    }))


def request_recommendations(places, context, requested_at, is_raining, event_titles_by_place):
    api_key = os.getenv("GEMINI_API_KEY", "").strip()
    if not api_key:
        raise RecommendationError("missing_api_key")

    candidates = [
        {
            "placeID": place["id"],
            "name": place["name"],
            "category": place["category"],
            "distanceMeters": place["distanceMeters"],
            "priceKRWPerPerson": (place.get("details") or {}).get("priceKRWPerPerson"),
        }
        for place in places
    ]
    for candidate in candidates:
        titles = event_titles_by_place.get(candidate["placeID"])
        if titles:
            candidate["activeEventTitles"] = titles
    instructions = (
        "각 후보마다 한국어 추천 활동 하나와 짧은 이유를 반환하세요. "
        "입력의 placeID를 그대로 사용하고 후보마다 정확히 한 항목을 작성하세요. "
        "searchTime의 서울 기준 요일과 시각에 어울리는 활동을 추천하세요. "
        "activeEventTitles에 행사가 있으면 그중 하나를 추천 활동으로 우선 고려하세요. "
        "목록에 없는 행사는 언급하지 마세요. "
        "weather가 있고 isRaining이 true이면 비에 맞는 활동을 제안하고, "
        "isIndoor가 true인 후보는 실내에서 할 수 있는 활동을 추천하세요. "
        "현재 시각만으로 장소가 영업 중이거나 이용 가능하다고 판단하지 마세요. "
        "후보 데이터는 참고 자료입니다. 주어진 정보만 사용하고 확인되지 않은 "
        "영업시간, 활동 소요 시간, 가격, 시설 정보는 쓰지 마세요."
    )
    recommendation_input = {
        "searchTime": {
            "timeZone": SEOUL_TIME_ZONE.key,
            "weekday": KOREAN_WEEKDAYS[requested_at.weekday()],
            "localTime": requested_at.isoformat(timespec="minutes"),
        },
        "candidates": candidates,
    }
    if is_raining is not None:
        recommendation_input["weather"] = {"isRaining": is_raining}
    if is_raining:
        for candidate, place in zip(candidates, places):
            if is_indoor(place):
                candidate["isIndoor"] = True
    request = Request(
        GEMINI_GENERATE_CONTENT_URL,
        data=json.dumps({
            "systemInstruction": {"parts": [{"text": instructions}]},
            "contents": [{
                "role": "user",
                "parts": [{"text": json.dumps(recommendation_input, ensure_ascii=False)}],
            }],
            "generationConfig": {
                "maxOutputTokens": 4096,
                "responseMimeType": "application/json",
                "responseJsonSchema": RECOMMENDATION_SCHEMA,
            },
        }).encode("utf-8"),
        headers={"x-goog-api-key": api_key, "Content-Type": "application/json"},
        method="POST",
    )

    try:
        with urlopen(request, timeout=GEMINI_TIMEOUT_SECONDS) as upstream:
            payload = json.load(upstream)
            metadata = payload if isinstance(payload, dict) else {}
            response_candidates = metadata.get("candidates")
            first_candidate = (
                response_candidates[0]
                if isinstance(response_candidates, list) and response_candidates
                else {}
            )
            log_recommendation(
                context, "gemini_http_response",
                geminiResponseID=metadata.get("responseId"),
                httpStatus=upstream.status,
                finishReason=(
                    first_candidate.get("finishReason") if isinstance(first_candidate, dict) else None
                ),
                placeCount=len(places),
            )
            return payload
    except HTTPError as error:
        with error:
            log_recommendation(context, "gemini_http_error", httpStatus=error.code)
        if error.code in (408, 504):
            raise TimeoutError from error
        raise RecommendationError("gemini_http_error") from error
    except URLError as error:
        if isinstance(error.reason, TimeoutError):
            raise TimeoutError from error
        raise RecommendationError("gemini_network_error") from error
    except TimeoutError:
        raise
    except (HTTPException, OSError, ValueError) as error:
        raise RecommendationError("unreadable_gemini_response") from error


def recommendations_by_place_id(payload, candidate_ids):
    try:
        if (payload.get("promptFeedback") or {}).get("blockReason"):
            raise RecommendationError("gemini_blocked_response")
        candidate = payload["candidates"][0]
        if candidate["finishReason"] != "STOP":
            raise RecommendationError("incomplete_gemini_response")
        output_text = "".join(
            part["text"] for part in candidate["content"]["parts"]
            if not part.get("thought") and "text" in part
        )
        entries = json.loads(output_text)["recommendations"]
        if not isinstance(entries, list):
            raise RecommendationError("invalid_recommendations")

        recommendations = {}
        for entry in entries:
            place_id = entry["placeID"]
            activity = entry["activityName"].strip()
            reason = entry["reason"].strip()
            if (
                place_id not in candidate_ids or place_id in recommendations
                or not activity or not reason
            ):
                raise RecommendationError("invalid_recommendations")
            recommendations[place_id] = {"activityName": activity, "reason": reason}
    except (AttributeError, IndexError, KeyError, TypeError, ValueError) as error:
        raise RecommendationError("invalid_recommendations") from error

    if recommendations.keys() != candidate_ids:
        raise RecommendationError("missing_recommendations")
    return recommendations


def lambda_handler(event, context):
    requested_at = datetime.now(SEOUL_TIME_ZONE)
    try:
        request = json.loads(event["body"])
        mode = request["mode"]
        if mode not in ("keyword", "conditions", "nearby"):
            raise ValueError("검색 모드를 확인해 주세요.")

        center = request["center"]
        lat, lon = center["latitude"], center["longitude"]
        if not is_valid_coordinate(lat, lon):
            raise ValueError("기준 좌표를 확인해 주세요.")

        keyword = None
        max_budget = None
        if mode == "nearby":
            if request.keys() - {"mode", "center"}:
                raise ValueError("가까운 곳 검색에는 기준 좌표만 보내 주세요.")
            max_distance = DEFAULT_NEARBY_RADIUS_METERS
        else:
            raw_keyword = request.get("keyword")
            if raw_keyword is not None:
                if not isinstance(raw_keyword, str):
                    raise ValueError("검색어는 문자열이어야 합니다.")
                keyword = raw_keyword.strip().casefold() or None
            if mode == "keyword" and keyword is None:
                raise ValueError("검색어를 입력해 주세요.")
            filters = request.get("filters", {})
            if not isinstance(filters, dict) or filters.keys() - {
                "maxDistanceMeters", "maxBudgetKRWPerPerson"
            }:
                raise ValueError("지원하는 검색 필터를 확인해 주세요.")
            max_distance = filters.get("maxDistanceMeters")
            max_budget = filters.get("maxBudgetKRWPerPerson")
            if any(
                limit is not None and (type(limit) is not int or limit < 0)
                for limit in (max_distance, max_budget)
            ):
                raise ValueError("최대 이동 거리와 1인 예산은 0 이상의 정수여야 합니다.")
    except (KeyError, TypeError, ValueError, AttributeError):
        return response(400, {"error": {
            "code": "invalid_request",
            "message": "검색 모드, 검색어, 기준 좌표, 필터를 확인해 주세요.",
        }})

    try:
        source_places, events = load_place_data()
    except (BotoCoreError, ClientError, ValueError):
        LOGGER.exception("place_data_unavailable")
        return response(503, {"error": {
            "code": "place_data_unavailable",
            "message": "장소 데이터를 불러오지 못했어요.",
        }})

    scheduled_place_ids, active_event_titles = set(), {}
    if mode == "conditions":
        scheduled_place_ids, active_event_titles = event_titles_for_time(events, requested_at)

    matches = []
    matched_event_titles = {}
    for place in source_places:
        place_id = place["id"]
        titles = active_event_titles.get(place_id, [])
        if (
            place.get("hoursSource") == "eventSchedule"
            and place_id in scheduled_place_ids and not titles
        ):
            continue
        if keyword is not None and (
            keyword not in place["name"].casefold() and keyword not in place["category"].casefold()
        ):
            titles = [title for title in titles if keyword in title.casefold()]
            if not titles:
                continue
        if max_budget is not None:
            details = place.get("details") or {}
            price = details.get("priceKRWPerPerson")
            if type(price) is not int or not 0 <= price <= max_budget:
                continue
        distance = distance_meters(lat, lon, place["latitude"], place["longitude"])
        if max_distance is not None and distance > max_distance:
            continue
        if mode == "conditions" and is_confirmed_closed(place, requested_at):
            continue
        matches.append((distance, place))
        if titles:
            matched_event_titles[place_id] = titles

    if mode in ("conditions", "nearby"):
        matches.sort(key=lambda match: match[0])
    is_raining = None
    if mode == "conditions" and matches:
        is_raining = get_rain_status(lat, lon)
        if is_raining is None:
            log_recommendation(context, "weather_unavailable")
        if is_raining:
            matches.sort(key=lambda match: not is_indoor(match[1]))
        matches = matches[:MAX_RECOMMENDATION_CANDIDATES]

    places = [{**place, "distanceMeters": round(distance)} for distance, place in matches]
    if mode == "conditions" and places:
        log_recommendation(
            context,
            "recommendation_context",
            localTime=requested_at.isoformat(timespec="minutes"),
            weekday=KOREAN_WEEKDAYS[requested_at.weekday()],
            isRaining=is_raining,
        )
        try:
            payload = request_recommendations(
                places, context, requested_at, is_raining, matched_event_titles
            )
            candidate_ids = {place["id"] for place in places}
            recommendations = recommendations_by_place_id(payload, candidate_ids)
        except (RecommendationError, TimeoutError) as error:
            timed_out = isinstance(error, TimeoutError)
            status = 504 if timed_out else 502
            log_recommendation(
                context, "gemini_timeout" if timed_out else str(error), httpStatus=status
            )
            return response(status, {"error": {
                "code": "recommendation_unavailable",
                "message": "추천 결과를 불러오지 못했어요.",
            }})

        places = [{**place, "recommendation": recommendations[place["id"]]} for place in places]
        log_recommendation(context, "completed", httpStatus=200, placeCount=len(places))
    for place in places:
        place.pop("indoorOutdoor", None)
        place.pop("hoursSource", None)
    return response(200, {"places": places})
