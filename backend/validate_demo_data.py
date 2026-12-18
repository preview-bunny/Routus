"""S3에 업로드하기 전에 데모 장소와 행사 JSON을 검증합니다."""

import argparse
import json
import re
import sys
from datetime import date
from pathlib import Path


DEFAULT_DATA_PATH = Path(__file__).with_name("data") / "seongsu.json"
WEEKDAYS = {"mon", "tue", "wed", "thu", "fri", "sat", "sun"}
SEARCH_TAGS = {"food_pick", "date_spot", "indoor_activity"}
CLOCK_TIME = r"(?:[01][0-9]|2[0-3]):[0-5][0-9]"
CLOSING_TIME = rf"(?:{CLOCK_TIME}|24:00)"
# Lambda가 요일별 운영시간에서 지원하는 구분자와 자정 표기를 적용합니다.
OPENING_RANGE = re.compile(rf"({CLOCK_TIME})\s*[~～–-]\s*({CLOSING_TIME})")


def validate_opening_hours(schedule, field, errors):
    if not isinstance(schedule, dict):
        errors.append(f"{field} — 요일별 운영시간은 객체로 입력해 주세요.")
        return

    for weekday, periods in schedule.items():
        day_field = f"{field}.{weekday}"
        if weekday not in WEEKDAYS:
            errors.append(f"{day_field} — 요일은 mon부터 sun까지의 영문 약어를 사용해 주세요.")
        if not isinstance(periods, list):
            errors.append(f"{day_field} — 시간 범위 배열을 입력해 주세요. 휴무는 []입니다.")
            continue
        for index, period in enumerate(periods):
            match = OPENING_RANGE.fullmatch(period.strip()) if isinstance(period, str) else None
            if match is None or match[1] == match[2]:
                errors.append(f"{day_field}[{index}] — 시작과 종료가 다른 HH:MM~HH:MM을 입력해 주세요.")


def validate_activities(activities, field, errors):
    if not isinstance(activities, list):
        errors.append(f"{field} — 활동 목록은 배열로 입력해 주세요.")
        return

    for index, activity in enumerate(activities):
        activity_field = f"{field}[{index}]"
        if not isinstance(activity, dict):
            errors.append(f"{activity_field} — 활동은 객체로 입력해 주세요.")
            continue
        duration = activity.get("durationMinutes")
        if type(duration) is not int or duration <= 0:
            errors.append(f"{activity_field}.durationMinutes — 분 단위의 양의 정수를 입력해 주세요.")


def validate_search_tags(tags, field, errors):
    if not isinstance(tags, dict):
        errors.append(f"{field} — 태그와 선정 근거를 객체로 입력해 주세요.")
        return

    for tag, reason in tags.items():
        if tag not in SEARCH_TAGS:
            errors.append(f"{field}.{tag} — 지원하는 검색 태그를 사용해 주세요.")
        if not isinstance(reason, str) or not reason.strip():
            errors.append(f"{field}.{tag} — 구체적인 선정 근거를 입력해 주세요.")


def validate_places(places, errors):
    first_index_by_id = {}
    for index, place in enumerate(places):
        field = f"places[{index}]"
        if not isinstance(place, dict):
            errors.append(f"{field} — 장소는 객체로 입력해 주세요.")
            continue

        place_id = place.get("id")
        if isinstance(place_id, str) and place_id.strip():
            field += f" ({place_id})"
            first_index = first_index_by_id.setdefault(place_id, index)
            if first_index != index:
                errors.append(f"{field}.id — places[{first_index}]와 장소 ID가 중복됩니다.")
        else:
            errors.append(f"{field}.id — 비어 있지 않은 문자열을 입력해 주세요.")

        for key in ("name", "category"):
            value = place.get(key)
            if not isinstance(value, str) or not value.strip():
                errors.append(f"{field}.{key} — 비어 있지 않은 문자열을 입력해 주세요.")
        for key, limit in (("latitude", 90), ("longitude", 180)):
            value = place.get(key)
            if type(value) not in (int, float) or not -limit <= value <= limit:
                errors.append(f"{field}.{key} — {-limit}부터 {limit} 사이의 숫자를 입력해 주세요.")

        details = place.get("details")
        if isinstance(details, dict):
            display_hours = details.get("openingHoursText")
            if display_hours is not None and not isinstance(display_hours, str):
                errors.append(f"{field}.details.openingHoursText — 화면에 표시할 문구를 입력해 주세요.")
            if "openingHoursByWeekday" in details:
                validate_opening_hours(
                    details["openingHoursByWeekday"], f"{field}.details.openingHoursByWeekday", errors
                )
            elif isinstance(display_hours, str) and display_hours.strip().startswith("매일 "):
                match = OPENING_RANGE.fullmatch(display_hours.strip().removeprefix("매일 ").strip())
                if match is None or match[1] == match[2]:
                    errors.append(f"{field}.details.openingHoursText — 매일 HH:MM~HH:MM 형식을 확인해 주세요.")
        elif details is not None:
            errors.append(f"{field}.details — 상세 정보는 객체로 입력해 주세요.")
        if "activities" in place:
            validate_activities(place["activities"], f"{field}.activities", errors)
        if "searchTags" in place:
            validate_search_tags(place["searchTags"], f"{field}.searchTags", errors)

    return first_index_by_id


def validate_date(value, field, errors):
    if isinstance(value, str) and re.fullmatch(r"[0-9]{4}-[0-9]{2}-[0-9]{2}", value):
        try:
            return date.fromisoformat(value)
        except ValueError:
            pass
    errors.append(f"{field} — 실제 달력 날짜를 YYYY-MM-DD 형식으로 입력해 주세요.")
    return None


def validate_event_hours(hours, field, errors):
    if not isinstance(hours, dict):
        errors.append(f"{field} — 행사 관람시간은 객체로 입력해 주세요.")
        return

    times = {}
    keys = ["opensAt", "closesAt"]
    if "lastEntryAt" in hours:
        keys.append("lastEntryAt")
    for key in keys:
        value = hours.get(key)
        pattern = CLOSING_TIME if key == "closesAt" else CLOCK_TIME
        if isinstance(value, str) and re.fullmatch(pattern, value):
            times[key] = value
        else:
            errors.append(f"{field}.{key} — HH:MM 형식으로 입력해 주세요. 24:00은 마감에만 쓸 수 있습니다.")

    opens_at, closes_at = times.get("opensAt"), times.get("closesAt")
    last_entry = times.get("lastEntryAt")
    if opens_at and closes_at and opens_at >= closes_at:
        errors.append(f"{field}.closesAt — 개장 시각보다 늦어야 합니다.")
    elif opens_at and closes_at and last_entry and not opens_at <= last_entry < closes_at:
        errors.append(f"{field}.lastEntryAt — 개장 시각 이상, 마감 시각 미만이어야 합니다.")


def validate_events(events, place_ids, errors):
    for index, event in enumerate(events):
        field = f"events[{index}]"
        if not isinstance(event, dict):
            errors.append(f"{field} — 행사는 객체로 입력해 주세요.")
            continue

        place_id = event.get("placeID")
        event_id = event.get("id")
        if isinstance(event_id, str) and event_id.strip():
            field += f" ({event_id})"
        if isinstance(place_id, str) and place_id.strip():
            field += f" [장소 {place_id}]"
        if not isinstance(place_id, str) or place_id not in place_ids:
            errors.append(f"{field}.placeID — places에 등록된 장소 ID를 입력해 주세요.")
        title = event.get("title")
        if not isinstance(title, str) or not title.strip():
            errors.append(f"{field}.title — 행사 이름을 입력해 주세요.")

        starts_on = validate_date(event.get("startsOn"), f"{field}.startsOn", errors)
        ends_on = validate_date(event.get("endsOn"), f"{field}.endsOn", errors)
        if starts_on and ends_on and starts_on > ends_on:
            errors.append(f"{field}.endsOn — 종료일은 시작일과 같거나 이후여야 합니다.")
        if "dailyHours" in event:
            validate_event_hours(event["dailyHours"], f"{field}.dailyHours", errors)


def validate_demo_data(data):
    """파일에서 찾은 모든 검증 오류를 항목 경로와 함께 반환합니다."""
    if not isinstance(data, dict):
        return ["JSON 최상위 값은 객체여야 합니다."]

    errors = []
    places = data.get("places")
    events = data.get("events", [])
    if not isinstance(places, list):
        errors.append("places — 장소 목록은 배열로 입력해 주세요.")
    if not isinstance(events, list):
        errors.append("events — 행사 목록은 배열로 입력해 주세요.")
    if errors:
        return errors

    place_ids = validate_places(places, errors)
    validate_events(events, place_ids, errors)
    return errors


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("path", type=Path, nargs="?", default=DEFAULT_DATA_PATH, help="검증할 JSON 파일 경로")
    path = parser.parse_args(argv).path
    try:
        with path.open(encoding="utf-8") as source:
            data = json.load(source)
    except json.JSONDecodeError as error:
        print(f"{path}:{error.lineno}:{error.colno} — JSON 문법 오류 ({error.msg})", file=sys.stderr)
        return 1
    except (OSError, UnicodeError) as error:
        print(f"{path} — 파일을 읽을 수 없습니다. ({error})", file=sys.stderr)
        return 1

    errors = validate_demo_data(data)
    if errors:
        print(f"{path} — 검증 실패 ({len(errors)}건)", file=sys.stderr)
        for error in errors:
            print(f"- {error}", file=sys.stderr)
        return 1

    print(f"{path} — 검증 통과 (장소 {len(data['places'])}곳, 행사 {len(data.get('events', []))}건)")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
