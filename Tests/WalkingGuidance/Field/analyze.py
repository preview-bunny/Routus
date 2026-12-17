"""WalkingDebug.csv 한 건을 기기 밖으로 전송하지 않고 Markdown으로 요약한다."""

import argparse
import csv
import math
import statistics
from collections import Counter
from dataclasses import dataclass
from datetime import datetime
from pathlib import Path
from typing import Optional


HEADER = (
    "utc event accuracy_m speed_mps offset_m destination_m "
    "remaining_m remaining_s route arrival next"
).split()
ERRORS = {
    "위치 접근 권한이 꺼져 있어요.": "위치 권한 거부",
    "이 기기에서는 위치 서비스를 사용할 수 없어요.": "위치 사용 제한",
    "현재 위치를 확인하지 못했어요.": "위치 수신 실패",
}
DIRECTIONS = {"직진", "좌회전", "우회전", "유턴", "목적지", ""}


@dataclass(frozen=True)
class Sample:
    line: int
    time: datetime
    event: str
    accuracy: Optional[float] = None
    speed: Optional[float] = None
    offset: Optional[float] = None
    destination: Optional[float] = None
    remaining: Optional[int] = None
    seconds: Optional[int] = None
    route: str = ""
    arrival: str = ""
    direction: str = ""


def parse_sample(line, values):
    """앱에서 실제로 생성하는 행 형식만 허용한다."""
    if len(values) != len(HEADER):
        raise ValueError("열 개수가 다릅니다")
    stamp, event, *fields = values
    time = datetime.fromisoformat(stamp.replace("Z", "+00:00"))
    if time.tzinfo is None:
        raise ValueError("시간대가 없습니다")

    def number(index, kind=float):
        value = kind(fields[index])
        if value < 0 or not math.isfinite(value):
            raise ValueError(f"{HEADER[index + 2]} 값이 잘못되었습니다")
        return value

    if event in ERRORS or event in ("시작", "종료", "일시 정지"):
        if any(fields):
            raise ValueError("상태 행에 측정값이 있습니다")
        return Sample(line, time, ERRORS.get(event, event))
    accuracy = number(0)
    speed = number(1) if fields[1] else None
    if event == "위치 부정확" and not any(fields[2:]):
        return Sample(line, time, event, accuracy, speed)
    route, arrival, direction = fields[6:]
    if event != "측정" or route not in ("이탈", "정상"):
        raise ValueError("측정 또는 경로 상태가 잘못되었습니다")
    if arrival not in ("미도착", "확인 중", "도착") or direction not in DIRECTIONS:
        raise ValueError("도착 상태 또는 다음 방향이 잘못되었습니다")
    return Sample(line, time, event, accuracy, speed, number(2), number(3),
                  number(4, int), number(5, int), route, arrival, direction)


def read_log(path):
    with path.open(encoding="utf-8-sig", newline="") as file:
        reader = csv.reader(file, strict=True)
        if next(reader, None) != HEADER:
            raise ValueError("WalkingDebug.csv의 11개 열과 순서를 확인하세요.")
        rows = []
        for values in reader:
            if not values:
                continue
            try:
                row = parse_sample(reader.line_num, values)
            except (ValueError, OverflowError) as error:
                raise ValueError(f"{reader.line_num}행을 확인하세요. {error}") from error
            if rows and (row.event == "시작" or rows[-1].event == "종료"):
                raise ValueError(f"{row.line}행부터 별도 기록입니다. 파일을 분리하세요.")
            rows.append(row)
    if not rows or rows[0].event != "시작":
        raise ValueError("기록 시작 행이 없습니다.")
    return rows


def stats(values, unit):
    if not values:
        return "미측정"
    return f"{statistics.fmean(values):.2f}{unit} / {max(values):.2f}{unit} ({len(values)}건)"


def analyze_rows(rows, gap=10, jump=20, speed=4, *, replay=False):
    """시각은 기록 시작 기준으로 표시하고 측정값이 없는 구간은 따로 다룬다."""
    start = rows[0].time
    events = Counter(row.event for row in rows)
    fixes = [row for row in rows if row.accuracy is not None]
    samples = [row for row in fixes if row.event == "측정"]
    intervals, timeline, warnings = [], [], []
    last_fix = previous = candidate = arrived = None
    off_route = False
    departures = returns = 0

    def mark(items, row, message):
        elapsed = (row.time - start).total_seconds()
        items.append(f"| {row.line} | {elapsed:.3f}초 | {message} |")

    for row in rows[1:]:
        if arrived and row.event != "종료":
            mark(warnings, row, "도착 후 추가 이벤트")
        if row.event == "종료":
            break
        if row.event != "측정":
            mark(timeline, row, row.event)
            candidate = previous = None
            if row.event == "일시 정지":
                last_fix = None
            if row.accuracy is None:
                continue

        # 정확도가 낮아도 센서 수신 간격과 품질 통계에는 포함한다.
        if last_fix:
            dt = (row.time - last_fix.time).total_seconds()
            if dt <= 0:
                mark(warnings, row, "측정 시각 중복 또는 역순")
                previous = candidate = None
            else:
                intervals.append(dt)
                if dt > gap:
                    mark(warnings, row, f"위치 수신 간격 {dt:.2f}초")
                    previous = None
        last_fix = row
        if row.event == "위치 부정확":
            if row.accuracy < 30:
                mark(warnings, row, "수평 오차와 측정 제외 상태 불일치")
            continue
        if row.accuracy > 30:
            mark(warnings, row, "수평 오차 30m 초과 위치 반영")
        if row.speed is not None and row.speed > speed:
            mark(warnings, row, f"보고된 보행 속도 {row.speed:g}m/s")

        # 0.1m 반올림 때문에 경계와 같은 값은 어느 쪽으로도 단정하지 않는다.
        outside = row.route == "이탈"
        if (outside and row.offset < 50) or (not outside and row.offset > 50):
            mark(warnings, row, f"경로 상태와 이격 거리 {row.offset:g}m 불일치")
        if outside != off_route:
            if outside:
                departures += 1
                mark(timeline, row, f"이탈 관측 · 경로 이격 {row.offset:g}m")
            else:
                returns += 1
                mark(timeline, row, f"복귀 관측 · 경로 이격 {row.offset:g}m")
            off_route = outside

        if previous and outside and (row.remaining, row.seconds) != (
            previous.remaining, previous.seconds
        ):
            mark(warnings, row, "이탈 중 잔여 거리 또는 시간 변경")
        if previous and previous.route == row.route == "정상" and row.arrival != "도착":
            delta = row.remaining - previous.remaining
            dt = (row.time - previous.time).total_seconds()
            if abs(delta) >= jump and abs(delta) > speed * dt:
                mark(warnings, row, f"잔여 거리 {delta:+d}m 변화 / {dt:.2f}초")
        previous = row

        if row.arrival == "미도착":
            if (not outside and row.direction == "목적지" and row.accuracy < 20
                    and row.destination < 30 and row.remaining <= 40):
                mark(warnings, row, "도착 조건 충족 후 확인 시작 누락 의심")
            candidate = None
            continue
        if outside or row.accuracy > 20 or row.destination > 30 or row.remaining > 40:
            mark(warnings, row, "도착 조건과 거리·정확도·경로 상태 불일치")
        elapsed = (row.time - candidate.time).total_seconds() if candidate else None
        if row.arrival == "확인 중":
            if row.direction != "목적지":
                mark(warnings, row, "마지막 구간 이전에 도착 확인 시작")
            if candidate is None or elapsed > 15:
                candidate = row
                mark(timeline, row, f"도착 확인 시작 · 직선 {row.destination:g}m")
            elif 2 < elapsed < 15:
                mark(warnings, row, "도착 확인 시간이 지났지만 확인 중 상태 유지")
        else:
            arrived = row
            mark(timeline, row, f"도착 · 직선 {row.destination:g}m")
            if elapsed is None:
                mark(warnings, row, "선행 도착 후보 없음 · 기록 시작 시점 또는 수신 중단 확인")
            elif not 2 <= elapsed <= 15:
                mark(warnings, row, f"도착 확인 간격 {elapsed:.3f}초 · 기준 2~15초")
            if row.remaining or row.seconds or row.direction:
                mark(warnings, row, "도착 후 잔여 거리·시간 또는 다음 방향이 남음")
            candidate = None

    complete = rows[-1].event == "종료"
    if not complete:
        mark(warnings, rows[-1], "종료 행 누락 · 마지막 관측까지 집계")
    if not samples:
        mark(warnings, rows[0], "유효한 측정 없음 · 안내 검증 불가")
    duration = (rows[-1].time - start).total_seconds()
    if duration < 0:
        raise ValueError("기록 종료 시각이 시작 시각보다 앞섭니다.")
    arrival = f"{(arrived.time - start).total_seconds():.2f}초" if arrived else "도착 미관측"
    if off_route:
        mark(timeline, rows[-1], "기록 끝까지 복귀 미관측")
    errors = sum(events[name] for name in ERRORS.values())
    status = "종료" if complete else "중단"
    lines = [
        "# 가상 보행 검증 보고서" if replay else "# 도보 안내 현장 검증 보고서", "",
        f"기록 {status} · 관측 시간 {duration:.2f}초 · 검토 항목 {len(warnings)}건", "",
        "| 항목 | 결과 |", "| --- | --- |",
        f"| 전체 위치 수신 / 유효 / 부정확 | {len(fixes)} / {len(samples)} / {events['위치 부정확']}건 |",
        f"| 수신 오류 / 일시 정지 | {errors} / {events['일시 정지']}건 |",
        f"| 이탈 관측 / 복귀 관측 | {departures} / {returns}회 |",
        f"| 기록 시작부터 도착까지 | {arrival} |", "",
        "| 측정값 | 평균 / 최대 (표본 수) |", "| --- | --- |",
        f"| GPS 수평 오차 | {stats([r.accuracy for r in fixes], 'm')} |",
        f"| 위치 수신 간격 | {stats(intervals, '초')} |",
        f"| 이동 속도 | {stats([r.speed for r in samples if r.speed is not None], 'm/s')} |",
        f"| 경로 이격 거리 | {stats([r.offset for r in samples], 'm')} |", "",
    ]
    for title, items in [("상태 변화", timeline), ("검토할 구간", warnings)]:
        lines.extend([f"## {title}", ""])
        if items:
            lines.extend(["| CSV 행 | 경과 시간 | 내용 |", "| --- | --- | --- |", *items, ""])
        else:
            lines.extend(["해당 기록 없음", ""])
    lines.extend([
        "## 현장 관찰 기록", "",
        "- 시험 구간과 출발 시 표시된 도보 거리(m) — 미기입",
        "- 기기·iOS·앱 커밋 — 미기입",
        "- 현재 위치와 경로선 일치, 회전 안내 — 미확인",
        "- 이탈 경고와 복귀, 실제 도착 지점 — 미확인",
        "- 종료 후 지도·검색 결과·스크롤 복원 — 미확인",
        "- 재현할 CSV 행과 화면 표시 — 미기입",
        "", "## 판독 기준", "",
        f"- 일시 정지 구간을 제외하고 수신 간격 {gap:g}초 초과, 속도 {speed:g}m/s 초과를 표시합니다.",
        f"- 연속 정상 측정에서 잔여 거리 변화가 {jump:g}m 이상이고 초당 {speed:g}m를 넘으면 표시합니다.",
        "- 시간은 기록 시작 기준이며 일시 정지를 포함합니다. 실제 출발 시점과 다를 수 있습니다.",
        "- 도착 시 잔여 거리는 0으로 바뀝니다. CSV로 실제 도착 위치나 조기 도착 여부를 확정할 수 없습니다.",
        "- 검토 표시는 현장 대조용입니다. 위치 오차, 방향 안내와 화면 복원은 체크리스트와 함께 확인하세요.",
        "",
    ])
    return "\n".join(lines), len(warnings)


def report(rows, gap=10, jump=20, speed=4, *, replay=False):
    return analyze_rows(rows, gap, jump, speed, replay=replay)[0]


def positive(value):
    number = float(value)
    if not math.isfinite(number) or number <= 0:
        raise argparse.ArgumentTypeError("0보다 큰 유한한 값을 지정하세요.")
    return number


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--simulation-speed", type=positive, help="시뮬레이터 재생 속도(m/s)")
    parser.add_argument("csv", type=Path, help="아이폰에서 공유한 CSV 파일")
    parser.add_argument("-o", "--output", type=Path, help="새 보고서 경로 (기본은 입력 파일 옆 .md)")
    parser.add_argument("--gap", type=positive, default=10, help="수신 공백 검토 기준(초)")
    parser.add_argument("--jump", type=positive, default=20, help="잔여 거리 급변 기준(m)")
    parser.add_argument("--speed", type=positive, default=4, help="속도 검토 기준(m/s)")
    args = parser.parse_args()
    output = args.output or args.csv.with_suffix(".md")
    try:
        # 재생 속도는 측정값의 소수 첫째 자리 반올림을 감안하고 보행 경고 기준과 분리한다.
        limit = max(args.speed, (args.simulation_speed or 0) + 0.1)
        text = report(read_log(args.csv), args.gap, args.jump, limit,
                      replay=args.simulation_speed is not None)
        with output.open("x", encoding="utf-8") as file:
            file.write(text)
    except FileExistsError:
        parser.error("기존 파일은 덮어쓰지 않습니다. -o 옵션으로 새 파일명을 지정하세요.")
    except (ValueError, OSError, csv.Error) as error:
        parser.error(str(error))
    print(f"보고서 생성 완료 — {output}")


if __name__ == "__main__":
    main()
