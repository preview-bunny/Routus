"""실제 사용자 기록 대신 앱과 같은 열과 인코딩의 모의 기록으로 검사한다."""

import csv
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

import analyze


def event(second, name):
    return [f"2026-01-01T00:00:{second:02d}.000Z", name] + [""] * 9


def fix(second, left=80, route="정상", arrival="미도착", accuracy=5, speed=1, offset=0):
    return event(second, "측정")[:2] + [
        accuracy, speed, offset, left, left, left, route, arrival,
        "" if arrival == "도착" else "목적지",
    ]


class FieldTests(unittest.TestCase):
    def setUp(self):
        directory = tempfile.TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        self.path = Path(directory.name) / "WalkingDebug.csv"

    def write(self, *rows):
        with self.path.open("w", newline="", encoding="utf-8-sig") as file:
            writer = csv.writer(file)
            writer.writerow(analyze.HEADER)
            writer.writerow(event(0, "시작"))
            writer.writerows(rows)

    def summary(self, *rows, **limits):
        self.write(*rows, event(55, "종료"))
        return analyze.report(analyze.read_log(self.path), **limits)

    def test_quality_and_privacy(self):
        bad = event(2, "위치 부정확")
        bad[2] = 35
        text = self.summary(fix(1, speed=0), bad, fix(3, speed=""))
        self.assertIn("15.00m / 35.00m (3건)", text)
        self.assertIn("0.00m/s / 0.00m/s (1건)", text)
        self.assertIn("1.00초 / 1.00초 (2건)", text)
        self.assertNotIn("2026-01-01", text)

    def test_detour_and_return(self):
        text = self.summary(
            fix(1), fix(2, route="이탈", offset=50), fix(3, route="이탈", offset=65),
            fix(4, left=31, offset=50), fix(5, left=29, arrival="확인 중"),
            fix(7, left=0, arrival="도착"),
        )
        self.assertIn("1 / 1회", text)
        self.assertIn("검토 항목 0건", text)
        self.assertIn("도착까지 | 7.00초", text)

    def test_detour_progress_is_frozen(self):
        text = self.summary(fix(1), fix(2, left=55, route="이탈", offset=62))
        self.assertIn("이탈 중 잔여", text)
        self.assertIn("복귀 미관측", text)

    def test_limits_and_pauses(self):
        rows = [fix(1), fix(2, left=60, speed=5), fix(13, left=22, accuracy=21),
                event(14, "일시 정지"), fix(40)]
        text = self.summary(*rows)
        self.assertIn("잔여 거리 -20m", text)
        self.assertIn("보행 속도 5m/s", text)
        self.assertIn("수신 간격 11.00초", text)
        self.assertNotIn("27.00초", text)
        self.assertNotIn("잔여 거리 -38m", text)
        self.assertIn("검토 항목 0건", self.summary(*rows, speed=6, jump=50, gap=12))

    def test_arrival_boundaries(self):
        for delay in [1, 2, 15, 16]:
            with self.subTest(delay=delay):
                text = self.summary(
                    fix(1, 30, arrival="확인 중", accuracy=20),
                    fix(1 + delay, 0, arrival="도착"),
                )
                self.assertEqual("도착 확인 간격" in text, delay not in [2, 15])
        text = self.summary(fix(1, 41, arrival="확인 중", accuracy=21))
        self.assertIn("도착 조건과", text)

    def test_interruption_resets_candidate(self):
        for name in ["일시 정지", "현재 위치를 확인하지 못했어요.", "위치 부정확"]:
            interruption = event(2, name)
            if name == "위치 부정확":
                interruption[2] = 31
            text = self.summary(
                fix(1, 10, arrival="확인 중"), interruption, fix(4, 0, arrival="도착")
            )
            self.assertIn("선행 도착 후보 없음", text)

    def test_incomplete_log(self):
        self.write(event(3, "위치 접근 권한이 꺼져 있어요."))
        text = analyze.report(analyze.read_log(self.path))
        self.assertIn("종료 행 누락", text)
        self.assertIn("유효한 측정 없음", text)
        self.assertIn("도착 미관측", text)
        self.assertIn("위치 권한 거부", text)
        self.assertIn("시각 중복", self.summary(fix(3), fix(3)))

    def test_arrival_candidate_and_rounding(self):
        self.assertIn("확인 시작 누락", self.summary(fix(1, left=29)))
        self.assertNotIn("확인 시작 누락", self.summary(fix(1, left=30)))
        self.assertNotIn("확인 시작 누락", self.summary(fix(1, left=29, accuracy=20)))
        self.assertIn("30m 초과", self.summary(fix(1, accuracy=31)))

    def test_invalid_inputs(self):
        for row in [fix(1, accuracy="nan"), fix(2, left=-1), ["short"], event(2, "시작")]:
            self.write(row)
            with self.assertRaisesRegex(ValueError, "3행"):
                analyze.read_log(self.path)
        self.path.write_text("utc,event\n", encoding="utf-8")
        with self.assertRaisesRegex(ValueError, "11개 열"):
            analyze.read_log(self.path)

    def test_simulated_speed_rounding(self):
        self.write(fix(1, speed=1.4), event(2, "종료"))
        command = [sys.executable, analyze.__file__, str(self.path)]
        subprocess.run(command + ["--simulation-speed", "1.35"], check=True, capture_output=True)
        text = self.path.with_suffix(".md").read_text(encoding="utf-8")
        self.assertIn("가상 보행", text)
        self.assertIn("검토 항목 0건", text)

    def test_cli_does_not_overwrite(self):
        self.write(fix(1), event(2, "종료"))
        command = [sys.executable, analyze.__file__, str(self.path)]
        subprocess.run(command, check=True, capture_output=True)
        target = self.path.with_suffix(".md")
        self.assertIn("현장 검증", target.read_text(encoding="utf-8"))
        target.write_text("수동 관찰 기록", encoding="utf-8")
        self.assertNotEqual(subprocess.run(command, capture_output=True).returncode, 0)
        self.assertEqual(target.read_text(encoding="utf-8"), "수동 관찰 기록")


if __name__ == "__main__":
    unittest.main()
