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


class RouteTests(unittest.TestCase):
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
