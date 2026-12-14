import json

PLACES = [
    {"id": "sample-cafe-01", "name": "리프 카페", "category": "카페",
     "latitude": 37.545, "longitude": 127.056},
    {"id": "sample-bookshop-01", "name": "틈새 서점", "category": "서점",
     "latitude": 37.544, "longitude": 127.057},
]


def response(status_code, content):
    return {
        "statusCode": status_code,
        "headers": {"content-type": "application/json"},
        "body": json.dumps(content, ensure_ascii=False),
    }


def lambda_handler(event, context):
    try:
        request = json.loads(event["body"])
        keyword = request["keyword"].strip().casefold()
        center = request["center"]
        lat, lon = center["latitude"], center["longitude"]

        if request["mode"] != "keyword" or not keyword:
            raise ValueError("검색 모드와 검색어를 확인해 주세요.")
        if not (
            type(lat) in (int, float) and -90 <= lat <= 90
            and type(lon) in (int, float) and -180 <= lon <= 180
        ):
            raise ValueError("기준 좌표를 확인해 주세요.")
        if request.get("filters", {}) != {}:
            raise ValueError("첫 실습에서는 filters를 빈 객체로 보내 주세요.")
    except (KeyError, TypeError, ValueError, AttributeError):
        return response(400, {"error": {
            "code": "invalid_request",
            "message": "검색 모드, 검색어, 기준 좌표, 필터를 확인해 주세요.",
        }})

    places = [
        place for place in PLACES
        if keyword in place["name"].casefold() or keyword in place["category"].casefold()
    ]
    return response(200, {"places": places})
