import io
import json
import unittest
from unittest.mock import patch
from urllib.error import HTTPError
from urllib.parse import parse_qs, urlsplit

from backend import lambda_function as api


def upstream(rows):
    return io.BytesIO(json.dumps({"documents": rows}).encode())


class LookupTests(unittest.TestCase):
    def setUp(self):
        key = patch.dict(api.os.environ, KAKAO_REST_API_KEY="test-key")
        key.start()
        self.addCleanup(key.stop)
        network = patch.object(api, "urlopen")
        self.network = network.start()
        self.addCleanup(network.stop)
        storage = patch.object(api, "load_place_data", side_effect=AssertionError("unexpected S3"))
        storage.start()
        self.addCleanup(storage.stop)

    def call(self, body, path="/regions/search", status=200, **extra):
        event = {"rawPath": path, "body": json.dumps(body), **extra}
        result = api.lambda_handler(event, None)
        self.assertEqual(result["statusCode"], status, result)
        return json.loads(result["body"])


class RegionTests(LookupTests):
    station = {"id": "123", "place_name": "성수역", "x": "127.056", "y": "37.544"}
    address = {"address_name": "서울 성동구 성수동", "x": "127.050", "y": "37.54"}

    def test_station_first_and_stable_ids(self):
        def fetch(request, timeout):
            self.assertEqual(request.get_header("Authorization"), "KakaoAK test-key")
            url = urlsplit(request.full_url)
            self.assertEqual(url.netloc, "dapi.kakao.com")
            query = parse_qs(url.query)
            self.assertEqual(query["query"], ["성수 & 역"])
            self.assertEqual(query["size"], ["10"])
            if url.path == "/v2/local/search/keyword.json":
                self.assertEqual(query["category_group_code"], ["SW8"])
                return upstream([self.station, dict(self.station, place_name="중복")])
            self.assertEqual(url.path, "/v2/local/search/address.json")
            self.assertNotIn("category_group_code", query)
            return upstream([self.address, self.address, dict(self.address, y="nan")])

        self.network.side_effect = fetch
        result = self.call({"query": " 성수 & 역 "}, "/stage/regions/search",
                           routeKey="POST /regions/search")
        self.assertEqual(self.network.call_count, 2)
        self.assertEqual(result["regions"], [
            {"id": "station-123", "name": "성수역", "subtitle": None,
             "center": {"latitude": 37.544, "longitude": 127.056}},
            {"id": "address-127.050-37.54", "name": "성수동", "subtitle": "서울 성동구",
             "center": {"latitude": 37.54, "longitude": 127.05}},
        ])

    def test_partial_failure_preserves_other_source(self):
        for failed, row, expected in (("keyword", self.address, "성수동"), ("address", self.station, "성수역")):
            def fetch(request, timeout):
                if failed in urlsplit(request.full_url).path:
                    raise TimeoutError
                return upstream([row])
            self.network.side_effect = fetch
            self.assertEqual(self.call({"query": "성수"})["regions"][0]["name"], expected)

    def test_empty_success(self):
        self.network.side_effect = lambda *a, **kw: upstream([])
        self.assertEqual(self.call({"query": "없는곳"}), {"regions": []})

    def test_two_failures_are_not_empty_success(self):
        for failure in (TimeoutError, lambda *a, **kw: io.BytesIO(b'{"error":"bad"}')):
            self.network.side_effect = failure
            result = self.call({"query": "성수"}, status=502)
            self.assertEqual(result["error"]["code"], "local_unavailable")

    def test_http_errors_are_sanitized(self):
        for status, body, code in [(400, {"code": -10}, "rate_limited"), (429, {}, "rate_limited"),
                                   (401, {}, "unauthorized"), (403, {"msg": "disabled"}, "service_disabled")]:
            def fetch(request, timeout):
                raise HTTPError(request.full_url, status, "", {}, io.BytesIO(json.dumps(body).encode()))
            self.network.side_effect = fetch
            result = self.call({"query": "성수"}, status=429 if code == "rate_limited" else 502)
            self.assertEqual(result["error"]["code"], code)
            self.assertNotIn("성수", str(result))

    def test_bad_request_does_not_call_kakao(self):
        for body in ([], {}, {"query": " "}, {"query": 3}, {"query": "a" * 201}):
            self.call(body, status=400)
        self.call({}, status=405, httpMethod="GET")
        with patch.dict(api.os.environ, KAKAO_REST_API_KEY=""):
            self.call({"query": "성수"}, status=503)
        self.network.assert_not_called()
