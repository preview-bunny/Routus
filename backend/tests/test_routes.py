import io
import json
import unittest
from collections import OrderedDict
from pathlib import Path
from unittest.mock import patch
from urllib.error import HTTPError
from urllib.parse import parse_qs, urlsplit

from backend import lambda_function as api


START = {"latitude": 37.0, "longitude": 127.0}
END = {"latitude": 37.002, "longitude": 127.003}
REQUEST = {"mode": "walking", "origin": START, "destination": END}
FIXTURE = Path(__file__).resolve().parents[2] / "Tests/WalkingGuidance/walking-route.json"


def upstream():
    return {
        "status": "OK",
        "route": {
            "properties": {"totalDistance": 240, "totalTime": 180},
            "legs": [
                {"steps": [{"path": {"points": [[127, 37], [127, 37.001]]}}]},
                {"steps": [{"properties": {"guidance": "직진"},
                            "path": {"points": [[], [127, 37.001], [127.003, 37.002]]}}]},
            ],
        },
    }


def payload(value):
    return io.BytesIO(json.dumps(value).encode())


class RouteTestCase(unittest.TestCase):
    def setUp(self):
        for replacement in (
            patch.dict(api.os.environ, KAKAO_REST_API_KEY="test-key"),
            patch.object(api, "walking_route_cache", OrderedDict()),
            patch.object(api, "load_place_data", side_effect=AssertionError("unexpected S3")),
        ):
            replacement.start()
            self.addCleanup(replacement.stop)
        network = patch.object(api, "urlopen", side_effect=lambda *a, **kw: payload(upstream()))
        self.network = network.start()
        self.addCleanup(network.stop)

    def call(self, body=REQUEST, status=200, **overrides):
        event = {"rawPath": "/routes/search", "body": json.dumps(body), **overrides}
        result = api.lambda_handler(event, None)
        self.assertEqual(result["statusCode"], status, result)
        return json.loads(result["body"])


class RouteTests(RouteTestCase):
    def test_walk_matches_ios_fixture_and_preserves_guidance(self):
        result = self.call(rawPath="/dev/routes/search", routeKey="POST /routes/search")
        self.assertEqual(result, json.loads(FIXTURE.read_text(encoding="utf-8")))
        self.network.assert_called_once()
        request = self.network.call_args.args[0]
        self.assertEqual(request.get_header("Authorization"), "KakaoAK test-key")
        url = urlsplit(request.full_url)
        self.assertEqual((url.netloc, url.path), ("dapi.kakao.com", "/v2/routing/walk"))
        self.assertEqual(parse_qs(url.query), {
            "start_x": ["127.0"], "start_y": ["37.0"], "end_x": ["127.003"], "end_y": ["37.002"],
        })

    def test_bicycle_uses_default_options(self):
        result = self.call(dict(REQUEST, mode="bicycle"), rawPath=None,
                           path="/routes/search", httpMethod="POST")
        self.assertEqual(result["routes"][0]["mode"], "bicycle")
        self.network.assert_called_once()
        url = urlsplit(self.network.call_args.args[0].full_url)
        self.assertEqual(url.path, "/v2/routing/bicycle")
        self.assertEqual(set(parse_qs(url.query)), {"start_x", "start_y", "end_x", "end_y"})

    def test_caches_only_recommendation_time(self):
        origin = (37.0, 127.0)
        deadline = api.monotonic() + 20
        self.assertEqual(api.walking_time_seconds(origin, END, "test-key", deadline), (180, "resolved"))
        self.assertEqual(self.network.call_args.kwargs["timeout"], 1)
        saved = api.walking_route_cache.copy()
        for mode in ("walking", "bicycle"):
            self.call(dict(REQUEST, mode=mode))
            self.assertEqual(self.network.call_args.kwargs["timeout"], api.ROUTE_TIMEOUT_SECONDS)
            self.assertEqual(api.walking_route_cache, saved)
        self.assertEqual(api.walking_time_seconds(origin, END, "test-key", deadline), (180, "cached"))
        self.assertEqual(self.network.call_count, 3)

    def test_reject_invalid_inputs_before_network(self):
        for body in [None, [], {}, dict(REQUEST, mode="invalid"), dict(REQUEST, mode=[]),
                     dict(REQUEST, origin=dict(START, latitude=True)),
                     dict(REQUEST, destination=dict(END, longitude=181)),
                     dict(REQUEST, origin=None), dict(REQUEST, origin=dict(START, latitude=-91))]:
            self.assertEqual(self.call(body, 400)["error"]["code"], "invalid_request")
        self.call(status=405, httpMethod="GET")
        self.call(status=405, routeKey="GET /routes/search")
        self.network.assert_not_called()

    def test_same_point_is_not_a_guidance_route(self):
        self.assertEqual(self.call(dict(REQUEST, destination=START), 422)["error"]["code"], "no_route")
        self.assertEqual(api.walking_time_seconds((37, 127), START, "", 0), (0, "same_location"))
        self.network.assert_not_called()

    def test_missing_key(self):
        with patch.dict(api.os.environ, KAKAO_REST_API_KEY=" "):
            self.call(status=503)
        self.network.assert_not_called()

    def test_route_errors(self):
        for status, expected in (("TOO_FAR_AWAY", "route_too_far"), ("SAME_POINT", "no_route"),
                                 ("ROUTE_RESULT_NOT_FOUND", "no_route")):
            self.network.side_effect = lambda *a, **kw: payload({"status": status})
            self.assertEqual(self.call(status=422)["error"]["code"], expected)

    def test_too_few_points(self):
        data = upstream()
        data["route"]["legs"] = [{"steps": [{"path": {"points": [[127, 37], [127, 37]]}}]}]
        self.network.side_effect = lambda *a, **kw: payload(data)
        self.call(status=422)

    def test_malformed_route_or_timeout(self):
        data = upstream()
        data["route"]["legs"][0]["steps"][0]["path"]["points"][0] = [127, 92]
        for bad in (data, {}, {"route": None}, {"route": {"properties": {"totalTime": -1}}}):
            self.network.side_effect = lambda *a, **kw: payload(bad)
            self.call(status=502)
        self.network.side_effect = TimeoutError()
        self.assertEqual(self.call(status=502)["error"]["code"], "route_unavailable")

    def test_kakao_errors_do_not_expose_coordinates_or_key(self):
        for status, expected in ((401, 503), (403, 503), (429, 429), (500, 502)):
            self.network.side_effect = HTTPError("url", status, "", {}, payload({"msg": "test-key"}))
            result = self.call(status=expected)
            self.assertNotIn("test-key", str(result))
            self.assertNotIn("127.003", str(result))


def driving_result():
    return {
        "result_code": 0,
        "summary": {"distance": 550, "duration": 120, "fare": {"taxi": 4500, "toll": 0}},
        "sections": [
            {"roads": [{"vertexes": [127, 37.0001, 127, 37.003]}],
             "guides": [{"distance": 315, "guidance": "우회전", "type": 2}]},
            {"roads": [{"vertexes": [127, 37.003, 127.003, 37.0021]}],
             "guides": [{"distance": 235, "guidance": "목적지"}]},
        ],
    }


class DrivingRouteTests(RouteTestCase):
    def drive(self, *routes, status=200):
        self.network.side_effect = lambda *a, **kw: payload({"routes": routes})
        return self.call(dict(REQUEST, mode="driving"), status)

    def test_first_success_matches_ios_fixture(self):
        result = self.drive({"result_code": 104}, driving_result(), {"result_code": 0})
        expected = FIXTURE.with_name("driving-route.json").read_text(encoding="utf-8")
        self.assertEqual(result, json.loads(expected))
        self.network.assert_called_once()
        request = self.network.call_args.args[0]
        self.assertEqual(request.get_header("Authorization"), "KakaoAK test-key")
        self.assertEqual(self.network.call_args.kwargs["timeout"], 8)
        url = urlsplit(request.full_url)
        self.assertEqual((url.netloc, url.path), ("apis-navi.kakaomobility.com", "/v1/directions"))
        self.assertEqual(parse_qs(url.query), {
            "origin": ["127.0,37.0"], "destination": ["127.003,37.002"], "summary": ["false"],
        })

    def test_missing_fare_and_guides(self):
        route = driving_result()
        del route["summary"]["fare"]
        for section in route["sections"]:
            del section["guides"]
        self.assertEqual(self.drive(route)["routes"][0]["driving"], {"guides": []})
        route["summary"]["fare"] = {"taxi": None, "toll": 0}
        self.assertEqual(self.drive(route)["routes"][0]["driving"], {"guides": [], "toll": 0})

    def test_nonconsecutive_repeated_point_preserved(self):
        route = driving_result()
        route["sections"][1]["roads"][0]["vertexes"] += [127, 37.0001]
        points = self.drive(route)["routes"][0]["coordinates"]
        self.assertEqual(len(points), 4)
        self.assertEqual(points[0], points[-1])

    def test_unavailable_roads_do_not_create_straight_line(self):
        route = driving_result()
        summary = route["summary"]
        for result in ({"result_code": 104}, {"result_code": 0},
                       dict(route, sections=[{"roads": []}]),
                       dict(route, summary=dict(summary, distance=0)),
                       dict(route, summary=dict(summary, duration=-1)),
                       dict(route, sections=[{"roads": [{"vertexes": [127, 37] * 2}]}])):
            self.assertEqual(self.drive(result, status=422)["error"]["code"], "no_route")
        self.assertEqual(self.drive(status=422)["error"]["code"], "no_route")

    def test_malformed_driving_coordinates(self):
        route = driving_result()
        for values in ([], [127, 37, 127.1], [181, 37], [127, -91], [True, 37], ["127", 37]):
            route["sections"][0]["roads"][0]["vertexes"] = values
            result = self.drive(route, status=502)
            self.assertEqual(result["error"]["code"], "invalid_route_response")

    def test_invalid_fare_and_guide_types(self):
        route = driving_result()
        route["summary"]["fare"]["taxi"] = True
        self.drive(route, status=502)
        route = driving_result()
        route["sections"][1]["guides"][0]["guidance"] = None
        self.drive(route, status=502)

    def test_driving_does_not_consume_or_update_walking_cache(self):
        key = ((37.0, 127.0), (37.002, 127.003))
        api.walking_route_cache[key] = (api.monotonic() + 300, 999)
        saved = api.walking_route_cache.copy()
        self.assertEqual(self.drive(driving_result())["routes"][0]["expectedTravelTimeSeconds"], 120)
        self.network.assert_called_once()
        self.assertEqual(api.walking_route_cache, saved)

    def test_driving_auth_quota_and_timeout(self):
        for status, detail, expected, code in (
            (401, {}, 503, "unauthorized"), (403, {"msg": "disabled"}, 503, "service_disabled"),
            (400, {"code": -10}, 429, "rate_limited"), (429, {}, 429, "rate_limited"),
        ):
            self.network.side_effect = HTTPError("url", status, "", {}, payload(detail))
            result = self.call(dict(REQUEST, mode="driving"), expected)
            self.assertEqual(result["error"]["code"], code)
        self.network.side_effect = TimeoutError()
        result = self.call(dict(REQUEST, mode="driving"), 502)
        self.assertEqual(result["error"]["code"], "route_unavailable")


def subway():
    return {
        "properties": {"totalTime": 220, "totalDistance": 600, "transfers": 0,
                       "fare": {"value": 1550}},
        "steps": [{"properties": {"type": "SUBWAY", "time": 220, "distance": 600,
                                  "vehicles": [{"name": "2호선"}]},
                   "path": {"points": [[127, 37], [127.003, 37.002]]}}],
    }


def mixed():
    return {
        "properties": {"totalTime": 520, "totalDistance": 850, "transfers": 1,
                       "fare": {"min": 1500, "max": 2500}},
        "steps": [
            {"properties": {"type": "BUS", "time": 120, "distance": 420,
                            "vehicles": [{"name": "2016"}, {"name": "2017"}],
                            "stops": [{"name": "성수역"}, {"name": "건대입구역"}]},
             "path": {"points": [[127, 37], [127.001, 37]]}},
            {"properties": {"type": "WALKING", "time": 80, "distance": 90, "guidance": "3번 출구"},
             "path": {"points": [[127.001, 37], [127.002, 37.001]]}},
            {"properties": {"type": "SUBWAY", "time": 320, "distance": 340,
                            "vehicles": [{"name": "7호선"}]},
             "path": {"points": [[127.002, 37.001], [127.003, 37.002]]}},
        ],
    }


class TransitTests(RouteTestCase):
    request = dict(REQUEST, mode="transit")

    def lookup(self, routes, status=200, code="OK"):
        self.network.side_effect = [payload({"status": code, "routes": routes})]
        return self.call(self.request, status)

    def test_shared_fixture_order_transfer_and_single_request(self):
        result = self.lookup([subway(), mixed()])
        self.assertEqual(result, json.loads(FIXTURE.with_name("transit-route.json").read_text()))
        self.network.assert_called_once()
        request = self.network.call_args.args[0]
        self.assertEqual(request.get_header("Authorization"), "KakaoAK test-key")
        url = urlsplit(request.full_url)
        self.assertEqual((url.netloc, url.path), ("dapi.kakao.com", "/v2/routing/publictraffic"))
        self.assertEqual(parse_qs(url.query), {
            "start_x": ["127.0"], "start_y": ["37.0"], "end_x": ["127.003"], "end_y": ["37.002"],
        })
        self.assertEqual(api.walking_route_cache, {})

    def test_skip_broken_candidates_without_shortcutting_transfer(self):
        for bad_step in (None, {}, {"points": []}, {"points": [[127, 91]]}, {"points": [[1]]}):
            broken = mixed()
            broken["steps"][1]["path"] = bad_step
            result = self.lookup([None, mixed(), broken, "bad", subway()])
            self.assertEqual([r["distanceMeters"] for r in result["routes"]], [850, 600])

    def test_bad_summary_and_invalid_steps(self):
        for key, value in (("totalTime", 0), ("totalDistance", True), ("transfers", -1)):
            route = subway()
            route["properties"][key] = value
            self.assertEqual(len(self.lookup([route, mixed()])["routes"]), 1)
        for key, value in (("type", "WALKING"), ("type", "CAR"), ("time", -1),
                           ("distance", False), ("stops", [None]), ("vehicles", {})):
            route = subway()
            route["steps"][0]["properties"][key] = value
            self.assertEqual(self.lookup([route], 502)["error"]["code"], "invalid_route_response")

    def test_loop_and_bus_only(self):
        route = subway()
        step = route["steps"][0]
        step["properties"]["type"] = "BUS"
        step["path"]["points"] = [[127, 37], [127, 37]]
        self.lookup([route], 502)
        step["path"]["points"] += [[128, 38], [127, 37]]
        self.assertEqual(self.lookup([route])["routes"][0]["coordinates"],
                         [[127, 37], [128, 38], [127, 37]])

    def test_optional_fare_and_free_ride(self):
        route = subway()
        for fare in (None, {}, {"value": True}, {"min": 2, "max": 1}, {"value": -1}):
            route["properties"]["fare"] = fare
            self.assertNotIn("fare", self.lookup([route])["routes"][0]["transit"])
        route["properties"]["fare"] = {"value": 0, "min": 1, "max": 2}
        self.assertEqual(self.lookup([route])["routes"][0]["transit"]["fare"], {"min": 0, "max": 0})

    def test_empty_vs_invalid(self):
        for code in ("OK", "NO_RESULTS", "STARTNODES_NULL", "ENDNODES_NULL", "EQUAL_POINTS"):
            self.assertEqual(self.lookup([], 422, code)["error"]["code"], "no_route")
        for routes, code in ((None, "OK"), ({}, "OK"), ([{}], "OK"), ([], "INVALID_REQUEST")):
            self.assertEqual(self.lookup(routes, 502, code)["error"]["code"], "invalid_route_response")

    def test_invalid_request_skips_network(self):
        self.call(dict(self.request, destination=START), 422)
        self.call(dict(self.request, origin={"latitude": 91, "longitude": 127}), 400)
        self.network.assert_not_called()

    def test_upstream_failures(self):
        self.network.side_effect = TimeoutError()
        self.assertEqual(self.call(self.request, 502)["error"]["code"], "route_unavailable")
        self.network.side_effect = HTTPError("url", 429, "", {}, payload({}))
        self.assertEqual(self.call(self.request, 429)["error"]["code"], "rate_limited")
