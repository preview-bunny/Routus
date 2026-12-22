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

    def test_exact_address_for_static_map(self):
        for kind, specific in (("ROAD_ADDR", True), ("REGION_ADDR", True), ("REGION", False)):
            self.network.reset_mock()
            self.network.return_value = upstream([dict(self.address, address_type=kind)])
            result = self.call({"query": "성수동", "mode": "exact"})
            self.assertEqual(result["center"], {"latitude": 37.54, "longitude": 127.05})
            self.assertEqual(result["hasSpecificAddress"], specific)
            self.network.assert_called_once()
            url = urlsplit(self.network.call_args.args[0].full_url)
            self.assertEqual(url.path, "/v2/local/search/address.json")
            self.assertEqual(parse_qs(url.query), {"query": ["성수동"], "analyze_type": ["exact"], "size": ["1"]})
        self.network.return_value = upstream([])
        self.assertIsNone(self.call({"query": "없는곳", "mode": "exact"})["center"])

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


class AddressTests(LookupTests):
    def lookup(self, kind, rows):
        self.network.return_value = upstream(rows)
        result = self.call({"kind": kind, "latitude": 37.54, "longitude": 127.05},
                           "/locations/address", httpMethod="POST")
        request = self.network.call_args.args[0]
        url = urlsplit(request.full_url)
        api_name = "coord2regioncode" if kind == "region" else "coord2address"
        self.assertEqual(url.path, f"/v2/local/geo/{api_name}.json")
        self.assertEqual(parse_qs(url.query), {"x": ["127.05"], "y": ["37.54"]})
        return result["address"]

    def test_legal_district_first(self):
        rows = [{"region_type": "H", "address_name": "서울특별시 성동구 성수2가3동"},
                {"region_type": "B", "address_name": " 서울특별시  성동구 성수동2가 "}]
        self.assertEqual(self.lookup("region", rows), "서울 성동구 성수동2가")
        self.network.assert_called_once()
        self.assertEqual(self.lookup("region", rows[:1]), "서울 성동구 성수2가3동")

    def test_street_precedes_lot_number(self):
        row = {"road_address": {"address_name": " 강남대로 1 "}, "address": {"address_name": "역삼동 1"}}
        self.assertEqual(self.lookup("street", [row]), "강남대로 1")
        self.network.assert_called_once()
        for road in (None, {"address_name": "  "}):
            self.assertEqual(self.lookup("street", [dict(row, road_address=road)]), "역삼동 1")

    def test_missing_address(self):
        for kind in ("region", "street"):
            self.assertIsNone(self.lookup(kind, []))

    def test_invalid_coordinates_or_kind(self):
        for values in ({"kind": "other"}, {"latitude": True}, {"longitude": 181},
                       {"latitude": -91}, {"latitude": None}, {"longitude": "127"}):
            self.call(dict({"kind": "street", "latitude": 37, "longitude": 127}, **values),
                      "/locations/address", 400)
        self.call({}, "/locations/address", 405, routeKey="GET /locations/address")
        self.network.assert_not_called()

    def test_upstream_timeout(self):
        self.network.side_effect = TimeoutError
        self.call({"kind": "street", "latitude": 37, "longitude": 127}, "/locations/address", 502)
        self.network.assert_called_once()
