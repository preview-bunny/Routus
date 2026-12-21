import Foundation

/// 실제 집계 자료형과 월간 화면의 표시 규칙을 함께 확인한다.
@main
enum MonthlySummaryChecks {
  /// 서울 12월 1일 자정과 같은 시각이다.
  static let date = ISO8601DateFormatter().date(from: "2026-11-30T15:00:00Z")!

  /// 같은 장소를 두 번씩 방문한 완료 기록으로 월간 집계를 만든다.
  ///
  /// - Parameter costs: 완료 순서대로 입력한 원 단위 지출이며 nil은 미입력이다.
  /// - Returns: 시간과 비용을 실제 저장소와 같은 규칙으로 계산한 월간 집계다.
  static func summary(costs: [Int?]) -> MonthlySummary {
    /// 동점인 두 활동과 가장 많이 한 산책을 섞어 정렬 순서까지 검사한다.
    let types = ["walk", "culture", "walk", "rest"]

    /// 서울 기준으로 같은 달에 완료한 활동들이다.
    let history = costs
      .enumerated()
      .map { index, cost in
        /// 첫 두 활동의 평균은 19.5분으로 반올림 대상이다.
        let minutes = [19, 20, 21, 20]

        /// 같은 월에 직접 완료한 활동 한 건이다.
        let item = ActivityCompletion(
          executionID: UUID(),
          completedAt: self.date,
          actualMinutes: minutes[index % minutes.count],
          actualCostKRW: cost,
          rating: .good
        )!

        return (String(index / 2), types[index % types.count], item)
      }

    return MonthlySummary(containing: self.date, history: history)
  }

  /// 시차, 시간 반올림, 금액과 유형별 순서 및 빈 상태를 확인한다.
  static func main() {
    /// 기획에 제시된 무료 세 건과 유료 세 건, 미입력 두 건을 포함한다.
    let mixed = self.summary(costs: [0, 0, 0, 4500, 4500, 4500, nil, nil])
    /// 화면에 표시할 금액과 시간을 확인한다.
    let model = MonthlySummaryViewModel(summary: mixed)
    precondition(model.monthTitle == "2026년 12월" && !model.isEmpty)
    precondition(model.headline == "활동 8회 완료")
    precondition(model.detail == "현장 활동 160분 · 평균 20분")
    precondition(model.sections[0].rows.first?.value == "4곳")
    precondition(model.sections[1].rows.map(\.value) == ["13,500원", "6회", "3회"])
    precondition(model.sections[2].rows.map(\.title) == ["운동·산책", "문화·전시", "휴식"])
    precondition(model.sections[2].rows.map(\.value) == ["4회", "2회", "2회"])

    /// 지출 기록이 없는 달에는 합계 금액을 추정하지 않는다.
    let missing = MonthlySummaryViewModel(summary: self.summary(costs: [nil, nil]))
    precondition(missing.detail == "현장 활동 39분 · 평균 20분")
    precondition(missing.sections[1].rows.map(\.value) == ["입력한 지출 없음"])
    /// 모두 무료인 달에도 입력 건수를 포함한다.
    let free = MonthlySummaryViewModel(summary: self.summary(costs: [0, 0]))
    precondition(free.sections[1].rows.map(\.value) == ["0원", "2회", "2회"])
    /// 완료 기록이 없으면 통계 대신 첫 활동 찾기만 표시한다.
    let empty = MonthlySummaryViewModel(summary: self.summary(costs: []))
    precondition(empty.isEmpty && empty.sections.isEmpty)
    print("서울 기준 월·시간·첫 방문·유형별 횟수·지출·빈 상태 검증 통과")
  }
}
