import json
from math import asin, cos, radians, sin, sqrt

EARTH_RADIUS_METERS = 6_371_008.8
DEFAULT_NEARBY_RADIUS_METERS = 500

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
    return response(200, {"places": places})
