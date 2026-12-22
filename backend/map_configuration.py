"""개발용 HTTP API v2 전용 Lambda. 검색 함수와 환경 변수 및 권한을 공유하지 않는다."""

import hashlib
import json
import os
import re
import secrets
import time


ROUTE = "POST /dev/config/map"
MAX_BODY_BYTES = 1024
ERRORS = {
    400: ("invalid_request", "지도 설정 요청을 확인해 주세요."),
    401: ("unauthorized", "지도 설정 접근 권한을 확인해 주세요."),
    403: ("forbidden", "지원하지 않는 개발 환경이에요."),
    404: ("not_found", "지도 설정 경로를 확인해 주세요."),
    405: ("method_not_allowed", "POST 요청만 지원해요."),
    503: ("config_unavailable", "지도 설정을 불러올 수 없어요."),
}


def response(status, body=None):
    headers = {"content-type": "application/json", "cache-control": "no-store"}
    if status == 401:
        headers["www-authenticate"] = "Bearer"
    if status == 405:
        headers["allow"] = "POST"
    if body is None:
        code, message = ERRORS[status]
        body = {"error": {"code": code, "message": message}}
    return {"statusCode": status, "headers": headers, "body": json.dumps(body, ensure_ascii=False)}


def unique_object(pairs):
    result = dict(pairs)
    if len(result) != len(pairs):
        raise ValueError("duplicate field")
    return result


def active_digests(registry, now):
    """중복 등록이나 잘못된 만료값은 일부만 허용하지 않고 전체 설정 오류로 처리한다."""
    entries = json.loads(registry, object_pairs_hook=unique_object)
    if not isinstance(entries, dict):
        raise ValueError("invalid registry")
    seen = set()
    active = []
    for name, entry in entries.items():
        if not re.fullmatch(r"[A-Za-z0-9_-]{1,32}", name) or not isinstance(entry, dict) or set(entry) != {"sha256", "expiresAt"}:
            raise ValueError("invalid entry")
        digest, expiry = entry["sha256"], entry["expiresAt"]
        if not isinstance(digest, str) or not re.fullmatch(r"[0-9a-f]{64}", digest) or digest in seen:
            raise ValueError("invalid digest")
        if type(expiry) is not int or not 0 < expiry <= now + 7 * 86400:
            raise ValueError("invalid expiry")
        seen.add(digest)
        if now < expiry:
            active.append(digest)
    return active


def authorized(headers, digests):
    if not isinstance(headers, dict):
        return False
    values = [v for k, v in headers.items() if k.lower() == "authorization"]
    if len(values) != 1 or not isinstance(values[0], str):
        return False
    # API Gateway v2는 같은 이름의 헤더를 쉼표로 합친다. 단일 토큰만 허용한다.
    match = re.fullmatch(r"(?i:Bearer) ([A-Za-z0-9_-]{43})", values[0], re.ASCII)
    if not match:
        return False
    digest = hashlib.sha256(match[1].encode("ascii")).hexdigest()
    return any(secrets.compare_digest(digest, expected) for expected in digests)


def positive_integer(name):
    raw = os.environ[name]
    if not re.fullmatch(r"[1-9][0-9]{0,8}", raw):
        raise ValueError("invalid positive integer")
    return int(raw)


def parse_body(event):
    raw = event.get("body")
    if (event.get("isBase64Encoded") or event.get("rawQueryString") or event.get("queryStringParameters")
            or not isinstance(raw, str) or len(raw.encode("utf-8")) > MAX_BODY_BYTES):
        raise ValueError("invalid payload")
    body = json.loads(raw, object_pairs_hook=unique_object)
    if not isinstance(body, dict) or set(body) - {"platform", "bundleID", "currentVersion"}:
        raise ValueError("invalid fields")
    for field in ("platform", "bundleID"):
        if not isinstance(body.get(field), str) or not body[field].strip():
            raise ValueError("missing identifier")
    version = body.get("currentVersion")
    if version is not None and (type(version) is not int or not 1 <= version <= 999_999_999):
        raise ValueError("invalid version")
    return body


def lambda_handler(event, context):
    """응답 외에 본문, 헤더, 설정값을 기록하지 않는다."""
    if not isinstance(event, dict) or event.get("version") != "2.0":
        return response(400)
    gateway = event.get("requestContext")
    http = gateway.get("http") if isinstance(gateway, dict) else None
    if not isinstance(http, dict) or http.get("method") != "POST":
        return response(405)
    if event.get("routeKey") != ROUTE or event.get("rawPath") != "/dev/config/map":
        return response(404)

    try:
        digests = active_digests(os.environ["MAP_DEV_TOKEN_HASHES"], time.time())
    except (KeyError, ValueError, RecursionError):
        return response(503)
    if not authorized(event.get("headers"), digests):
        return response(401)

    try:
        body = parse_body(event)
    except (ValueError, RecursionError):
        return response(400)

    try:
        bundle = os.environ["MAP_ALLOWED_BUNDLE_ID"]
        key = os.environ["KAKAO_NATIVE_APP_KEY"]
        version = positive_integer("MAP_CONFIG_VERSION")
        refresh = positive_integer("MAP_CONFIG_REFRESH_SECONDS")
        if not re.fullmatch(r"[A-Za-z0-9.-]+", bundle) or not re.fullmatch(r"[!-~]+", key):
            return response(503)
    except (KeyError, ValueError):
        return response(503)

    # 이 값들은 호환성 확인용이며 개발자 인증을 대체하지 않는다.
    if body["platform"] != "ios" or body["bundleID"] != bundle:
        return response(403)
    updated = body.get("currentVersion") != version
    payload = {"version": version, "updated": updated, "refreshAfterSeconds": refresh}
    if updated:
        payload["nativeAppKey"] = key
    return response(200, payload)
