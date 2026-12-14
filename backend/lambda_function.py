import json
import os
from http.client import HTTPException
from math import asin, cos, radians, sin, sqrt
from urllib.error import HTTPError, URLError
from urllib.request import Request, urlopen

EARTH_RADIUS_METERS = 6_371_008.8
DEFAULT_NEARBY_RADIUS_METERS = 500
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

PLACES = [
    {"id": "sample-cafe-01", "name": "리프 카페", "category": "카페",
     "latitude": 37.545, "longitude": 127.056,
     "details": {"priceKRWPerPerson": 8_000}},
    {"id": "sample-bookshop-01", "name": "틈새 서점", "category": "서점",
     "latitude": 37.544, "longitude": 127.057},
]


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


class RecommendationError(Exception):
    pass


def log_recommendation(context, result, **metadata):
    print(json.dumps({
        "event": "place_recommendation",
        "lambdaRequestID": getattr(context, "aws_request_id", None),
        "result": result,
        **metadata,
    }))


def request_recommendations(places, context):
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
    instructions = (
        "각 후보마다 한국어 추천 활동 하나와 짧은 이유를 반환하세요. "
        "입력의 placeID를 그대로 사용하고 후보마다 정확히 한 항목을 작성하세요. "
        "후보 데이터는 참고 자료입니다. 주어진 정보만 사용하고 확인되지 않은 "
        "영업시간, 활동 소요 시간, 가격, 시설 정보는 쓰지 마세요."
    )
    request = Request(
        GEMINI_GENERATE_CONTENT_URL,
        data=json.dumps({
            "systemInstruction": {"parts": [{"text": instructions}]},
            "contents": [{
                "role": "user",
                "parts": [{"text": json.dumps(candidates, ensure_ascii=False)}],
            }],
            "generationConfig": {
                "maxOutputTokens": 1024,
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
            log_recommendation(
                context, "gemini_http_response",
                geminiResponseID=payload.get("responseId") if isinstance(payload, dict) else None,
                httpStatus=upstream.status,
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
    try:
        request = json.loads(event["body"])
        mode = request["mode"]
        if mode not in ("keyword", "conditions", "nearby"):
            raise ValueError("검색 모드를 확인해 주세요.")

        center = request["center"]
        lat, lon = center["latitude"], center["longitude"]
        if not (
            type(lat) in (int, float) and -90 <= lat <= 90
            and type(lon) in (int, float) and -180 <= lon <= 180
        ):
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

    matches = []
    for place in PLACES:
        if keyword is not None and (
            keyword not in place["name"].casefold() and keyword not in place["category"].casefold()
        ):
            continue
        if max_budget is not None:
            details = place.get("details") or {}
            price = details.get("priceKRWPerPerson")
            if type(price) is not int or not 0 <= price <= max_budget:
                continue
        distance = distance_meters(lat, lon, place["latitude"], place["longitude"])
        if max_distance is not None and distance > max_distance:
            continue
        matches.append((distance, place))

    if mode == "nearby":
        matches.sort(key=lambda match: match[0])

    places = [{**place, "distanceMeters": round(distance)} for distance, place in matches]
    if mode == "conditions" and places:
        try:
            payload = request_recommendations(places, context)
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
    return response(200, {"places": places})
