import io
import tempfile
import unittest
from contextlib import redirect_stderr, redirect_stdout
from pathlib import Path

from backend.validate_demo_data import DEFAULT_DATA_PATH, main, validate_demo_data


def place(**overrides):
    return {
        "id": "cafe",
        "name": "카페",
        "category": "카페",
        "latitude": 37.54,
        "longitude": 127.05,
        **overrides,
    }


class DemoDataValidationTests(unittest.TestCase):
    def test_repository_fixture_passes_cli_validation(self):
        output = io.StringIO()
        with redirect_stdout(output):
            status = main([str(DEFAULT_DATA_PATH)])
        self.assertEqual(status, 0)
        self.assertIn("검증 통과", output.getvalue())

    def test_reports_all_invalid_place_fields_with_ids_and_indexes(self):
        data = {"places": [
            place(),
            place(latitude=True, longitude=181, details={"openingHoursByWeekday": {
                "mon": ["08:00~24:01", "20:00~20:00"],
                "monday": "휴무",
            }}, activities=[{"durationMinutes": False}, {"durationMinutes": 0}, {}]),
        ]}

        fields = [error.split(" — ", 1)[0] for error in validate_demo_data(data)]
        self.assertEqual(fields, [
            "places[1] (cafe).id",
            "places[1] (cafe).latitude",
            "places[1] (cafe).longitude",
            "places[1] (cafe).details.openingHoursByWeekday.mon[0]",
            "places[1] (cafe).details.openingHoursByWeekday.mon[1]",
            "places[1] (cafe).details.openingHoursByWeekday.monday",
            "places[1] (cafe).details.openingHoursByWeekday.monday",
            "places[1] (cafe).activities[0].durationMinutes",
            "places[1] (cafe).activities[1].durationMinutes",
            "places[1] (cafe).activities[2].durationMinutes",
        ])

    def test_search_tags_require_supported_keys_and_nonempty_reasons(self):
        data = {"places": [
            place(searchTags={"date_spot": "함께 전시를 관람할 수 있어요."}),
            place(id="other", searchTags={"unknown": "테스트", "food_pick": " "}),
            place(id="invalid", searchTags=["indoor_activity"]),
        ]}

        fields = [error.split(" — ", 1)[0] for error in validate_demo_data(data)]
        self.assertEqual(fields, [
            "places[1] (other).searchTags.unknown",
            "places[1] (other).searchTags.food_pick",
            "places[2] (invalid).searchTags",
        ])

    def test_event_dates_and_hours_identify_an_event_and_its_place(self):
        events = [
            {
                "id": "popup", "placeID": "cafe", "title": "팝업",
                "startsOn": "2026-12-18", "endsOn": "2026-12-17",
                "dailyHours": {"opensAt": "10:00", "closesAt": "18:00", "lastEntryAt": "18:00"},
            },
            {
                "id": "exhibit", "placeID": "missing", "title": "전시",
                "startsOn": "2026-02-30", "endsOn": "20261217",
                "dailyHours": {"opensAt": "20:00", "closesAt": "10:00"},
            },
        ]

        fields = [error.split(" — ", 1)[0] for error in validate_demo_data({
            "places": [place()], "events": events,
        })]
        self.assertEqual(fields, [
            "events[0] (popup) [장소 cafe].endsOn",
            "events[0] (popup) [장소 cafe].dailyHours.lastEntryAt",
            "events[1] (exhibit) [장소 missing].placeID",
            "events[1] (exhibit) [장소 missing].startsOn",
            "events[1] (exhibit) [장소 missing].endsOn",
            "events[1] (exhibit) [장소 missing].dailyHours.closesAt",
        ])

    def test_accepts_overnight_hours_closed_days_and_single_day_events(self):
        data = {
            "places": [
                place(details={"openingHoursByWeekday": {
                    "mon": ["18:00~02:00"], "tue": [], "wed": ["00:00~24:00"],
                }}),
                place(id="late-cafe", details={"openingHoursText": "매일 18:00~02:00"}),
            ],
            "events": [{
                "placeID": "cafe", "title": "당일 팝업",
                "startsOn": "2026-12-17", "endsOn": "2026-12-17",
            }],
        }
        self.assertEqual(validate_demo_data(data), [])

    def test_invalid_json_reports_file_line_and_column(self):
        with tempfile.TemporaryDirectory() as tmp:
            path = Path(tmp) / "invalid.json"
            path.write_text('{"places": [}', encoding="utf-8")
            output = io.StringIO()
            with redirect_stderr(output):
                status = main([str(path)])
        self.assertEqual(status, 1)
        self.assertIn("invalid.json:1:13 — JSON 문법 오류", output.getvalue())
