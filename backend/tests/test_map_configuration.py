"""독립 지도 설정 함수와 개발자별 토큰 발급 계약 검사."""

import contextlib
import io
import json
import os
import unittest
from unittest.mock import patch

from backend import issue_map_token as issuer
from backend import map_configuration as api


NOW = 1800000000
KEY = "dummy-native-key"
BODY = {"platform": "ios", "bundleID": "example.Routus"}


class MapConfigurationTests(unittest.TestCase):
    def setUp(self):
        with patch.object(issuer.secrets, "token_urlsafe", side_effect=["A" * 43, "B" * 43]):
            self.first, self.entries = issuer.issue("one", NOW)
            self.second, other = issuer.issue("two", NOW)
        self.entries.update(other)
        env = patch.dict(os.environ, {
            "MAP_DEV_TOKEN_HASHES": json.dumps(self.entries),
            "MAP_ALLOWED_BUNDLE_ID": BODY["bundleID"],
            "KAKAO_NATIVE_APP_KEY": KEY,
            "MAP_CONFIG_VERSION": "2",
            "MAP_CONFIG_REFRESH_SECONDS": "3600",
        }, clear=True)
        env.start()
        self.addCleanup(env.stop)
        clock = patch.object(api.time, "time", return_value=NOW)
        self.clock = clock.start()
        self.addCleanup(clock.stop)
        self.auth = "Bearer " + self.first

    def request(self, status, **changes):
        event = {
            "version": "2.0", "routeKey": "POST /dev/config/map", "rawPath": "/dev/config/map",
            "requestContext": {"http": {"method": "POST"}},
            "headers": {"authorization": self.auth}, "body": json.dumps(BODY),
        }
        log = io.StringIO()
        with contextlib.redirect_stdout(log), contextlib.redirect_stderr(log):
            result = api.lambda_handler({**event, **changes}, None)
        self.assertEqual(log.getvalue(), "")
        self.assertEqual(result["statusCode"], status)
        self.assertEqual(result["headers"]["cache-control"], "no-store")
        data = json.loads(result["body"])
        for value in (self.first, self.second, self.entries["one"]["sha256"]):
            self.assertNotIn(value, result["body"])
        if status != 200:
            self.assertEqual(set(data), {"error"})
            self.assertNotIn(KEY, result["body"])
        return data

    def test_first_request_and_version_change(self):
        for version in (None, 1, 3):
            data = self.request(200, body=json.dumps(dict(BODY, currentVersion=version)))
            self.assertEqual(data, {"version": 2, "updated": True,
                                    "refreshAfterSeconds": 3600, "nativeAppKey": KEY})

    def test_same_version_omits_key(self):
        data = self.request(200, body=json.dumps(dict(BODY, currentVersion=2)))
        self.assertEqual(data, {"version": 2, "updated": False, "refreshAfterSeconds": 3600})

    def test_missing_unknown_and_ambiguous_tokens(self):
        for headers in (None, {}, {"Authorization": "Bearer " + "C" * 43},
                        {"authorization": self.auth + "," + self.auth},
                        {"authorization": self.auth, "Authorization": self.auth},
                        {"authorization": "Basic " + self.first}, {"authorization": self.first}):
            self.assertEqual(self.request(401, headers=headers)["error"]["code"], "unauthorized")

    def test_expiration_boundary(self):
        self.clock.return_value = NOW + 604799
        self.request(200)
        for offset in (604800, 604801):
            self.clock.return_value = NOW + offset
            self.request(401)

    def test_individual_revocation(self):
        os.environ["MAP_DEV_TOKEN_HASHES"] = json.dumps({"two": self.entries["two"]})
        self.request(401)
        self.request(200, headers={"Authorization": "bearer " + self.second})
        os.environ["MAP_DEV_TOKEN_HASHES"] = "{}"
        self.request(401)

    def test_bad_registry_fails_closed(self):
        entry = self.entries["one"]
        for invalid in (entry, dict(entry, expiresAt=True), dict(entry, expiresAt=NOW * 1000),
                        dict(entry, sha256="bad"), {}, None):
            os.environ["MAP_DEV_TOKEN_HASHES"] = json.dumps({"one": entry, "two": invalid})
            self.request(503)
        for raw in ("[", "[]", '{"one":{},"one":{}}'):
            os.environ["MAP_DEV_TOKEN_HASHES"] = raw
            self.request(503)

    def test_missing_or_invalid_settings(self):
        for field in list(os.environ):
            with patch.dict(os.environ):
                del os.environ[field]
                self.request(503)
            with patch.dict(os.environ, {field: " "}):
                self.request(503)

    def test_wrong_client(self):
        for change in ({"platform": "android"}, {"bundleID": "another.app"}):
            self.request(403, body=json.dumps({**BODY, **change}))

    def test_request_validation(self):
        for version in (False, 0, -1, 1.2, "2", 1000000000):
            self.request(400, body=json.dumps(dict(BODY, currentVersion=version)))
        for body in (None, "[]", "{}", "{", json.dumps(dict(BODY, token=self.first)),
                     '{"platform":"ios","platform":"ios","bundleID":"example.Routus"}',
                     json.dumps(BODY) + " " * 1024):
            self.request(400, body=body)
        self.request(400, rawQueryString="token=xyz")
        self.request(400, isBase64Encoded=True)

    def test_route_isolation(self):
        self.request(400, version="1.0")
        self.request(404, rawPath="/places/search")
        self.request(404, routeKey="$default")
        self.request(405, requestContext={"http": {"method": "GET"}})

    def test_issue_separates_registration_from_token(self):
        output, registration = io.StringIO(), io.StringIO()
        with patch.object(issuer.sys, "argv", ["issue_map_token", "one"]), \
                patch.object(issuer.secrets, "token_urlsafe", return_value=self.first) as generate, \
                contextlib.redirect_stdout(output), contextlib.redirect_stderr(registration):
            issuer.main()
        generate.assert_called_once_with(32)
        self.assertEqual(output.getvalue(), self.first)
        self.assertEqual(json.loads(registration.getvalue()), {"one": self.entries["one"]})
        self.assertNotIn(self.first, registration.getvalue())
        with self.assertRaises(ValueError):
            issuer.issue("bad name", NOW)

    def test_terminal_refused_before_generation(self):
        with patch.object(issuer.sys, "argv", ["issue_map_token", "one"]), \
                patch.object(issuer.sys.stdout, "isatty", return_value=True), \
                patch.object(issuer.secrets, "token_urlsafe") as generate, \
                contextlib.redirect_stderr(io.StringIO()), self.assertRaises(SystemExit):
            issuer.main()
        generate.assert_not_called()
