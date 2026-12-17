"""성수역 응답별 GPX, 원본 경로, 위치 기록을 대조하고 개별 및 통합 보고서를 쓴다."""

import json
import math
import sys
import xml.etree.ElementTree as ET
from collections import Counter
from pathlib import Path

from analyze import analyze_rows, read_log


BANDS = ("≤50", "51~100", "101~200", "201~500", "501~1000", ">1000")


def inspect(base):
    route = json.loads(base.with_suffix(".json").read_text(encoding="utf-8"))
    xml = ET.parse(base.with_suffix(".gpx"))
    points = [(float(p.get("lat")), float(p.get("lon"))) for p in xml.findall("{*}wpt")]
    for pin, point in (("origin", points[0]), ("destination", points[-1])):
        if point != (route[pin]["latitude"], route[pin]["longitude"]):
            raise ValueError(f"{base.name} GPX 핀 불일치")
    # 성수역 부근의 짧은 구간별 위도에 맞춰 재생 길이를 계산한다.
    length = sum(
        math.hypot(a - c, (b - d) * math.cos(math.radians((a + c) / 2))) * 111_195
        for (a, b), (c, d) in zip(points, points[1:])
    )
    rows = read_log(base.with_suffix(".csv"))
    text, warning_count = analyze_rows(rows, replay=True)
    base.with_suffix(".md").write_text(text, encoding="utf-8")
    fixes = [row for row in rows if row.event == "측정"]
    issues = []
    if not fixes or rows[-1].event != "종료":
        issues.append("기록 누락")
    else:
        if fixes[0].remaining != route["distance"] or fixes[0].seconds != route["seconds"]:
            issues.append("출발 잔여 값")
        if fixes[0].route == "이탈":
            issues.append("출발 이탈")
        elif any(row.route == "이탈" for row in fixes):
            issues.append("도중 이탈")
        if fixes[-1].arrival != "도착" or fixes[-1].remaining != 0:
            issues.append("미도착")
        if warning_count:
            issues.append("CSV 검토")
    return route["distance"], length, len(fixes), issues


def summarize(samples, output):
    catalog = json.loads((samples / "places.json").read_text(encoding="utf-8"))["places"]
    ids = [i for i, p in enumerate(catalog) if p["name"].startswith("[가상]")]
    if not ids:
        raise ValueError("가상 장소가 없습니다.")
    counts, failed, issues = Counter(), Counter(), Counter()
    details = []
    total_fixes = large_gap = 0
    for index in ids:
        distance, length, fix_count, flags = inspect(output / str(index))
        band = sum(distance > limit for limit in (50, 100, 200, 500, 1000))
        counts[band] += 1
        failed[band] += bool(flags)
        issues.update(flags)
        total_fixes += fix_count
        large_gap += abs(distance - length) >= 50
        details.append(f"| [{index}]({index}.md) | {distance} | {length:.1f} | "
                       f"{fix_count} | {', '.join(flags) or '정상'} |")
    lines = [
        "# 성수역 가상 보행 검증", "",
        f"저장된 카카오 응답 {len(ids)}곳 · 합성 측정 {total_fixes:,}건 · 검토 {sum(failed.values())}곳",
        "", "| 제공 거리(m) | 장소 | 검토 |", "| --- | ---: | ---: |",
        *[f"| {band} | {counts[i]} | {failed[i]} |" for i, band in enumerate(BANDS)],
        "", f"서버 거리와 GPX 길이 차이가 50m 이상인 곳은 {large_gap}곳입니다.",
        "표시선에서 잘린 구간과 핀 연결 때문에 길이가 달라집니다. 이 수치는 현장 오차가 아닙니다.",
        "GPS는 초당 1.35m 이동과 5m 수평 오차를 가정합니다. 실제 통행 가능 여부는 미확인입니다.",
        "", "## 장소별 결과", "",
        "| 응답 순번 | 제공 거리(m) | GPX 길이(m) | 측정 건수 | 확인 사항 |",
        "| --- | ---: | ---: | ---: | --- |", *details, "",
    ]
    synthetic = output / "synthetic-50.csv"
    if synthetic.exists():
        _, _, _, flags = inspect(synthetic.with_suffix(""))
        lines += ["## 별도 모의 50m 직선", "", ", ".join(flags) or "정상", ""]
        issues.update(flags)
    (output / "summary.md").write_text("\n".join(lines), encoding="utf-8")
    print(lines[2], dict(issues))
    if issues:
        raise SystemExit(1)


if __name__ == "__main__":
    summarize(Path(sys.argv[1]), Path(sys.argv[2]))
