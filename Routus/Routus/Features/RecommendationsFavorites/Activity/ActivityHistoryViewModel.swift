import Foundation

/// 마이페이지와 활동 기록이 같은 월간 집계와 완료 내역을 사용하도록 한다.
@MainActor
struct ActivityHistoryViewModel {
  /// 진행 화면과 공유하는 기기 저장소다.
  let store: FileActivityStore
  /// 시간대 변경과 무관하게 집계할 월에 속하는 시각이다.
  let date: Date

  /// 선택한 달의 현장 시간과 지출 통계다.
  var summary: MonthlySummary { self.store.monthlySummary(containing: self.date) }

  /// 마이페이지의 기록 행에 표시할 이번 달 요약이다.
  var overview: String {
    /// 같은 시점에 계산한 완료 횟수와 시간이다.
    let month = self.summary
    guard
      month.completedCount > 0
    else {
      return "이번 달 완료한 활동이 없어요"
    }

    return "이번 달 \(month.completedCount)회 · 총 \(month.totalMinutes)분"
  }

  /// 미입력과 전부 무료인 달을 구분하는 요약이다.
  var spending: String {
    /// 모든 실제 지출과 입력 횟수를 합산한 결과다.
    let month = self.summary
    guard
      month.expenseCount > 0
    else {
      return "입력한 지출 없음"
    }

    return "지출 \(month.totalCostKRW.formatted())원"
      + " · 입력 \(month.expenseCount)회 · 무료 \(month.freeCount)회"
  }

  /// 유형별 완료 횟수를 많은 순서로 표시하고 동점은 코드순으로 정렬한다.
  var activities: String {
    /// 서버 활동 코드에 맞춘 표시 이름이다.
    let titles = [
      "rest": "휴식", "walk": "운동·산책", "solo": "혼자만의 시간", "food": "맛집 탐방",
      "date": "데이트", "culture": "문화·전시", "preview": "미리보기"
    ]

    return self.summary.countsByActivityType
      .sorted { lhs, rhs in
        lhs.value == rhs.value ? lhs.key < rhs.key : lhs.value > rhs.value
      }
      .map { "\(titles[$0.key] ?? $0.key) \($0.value)회" }
      .joined(separator: " · ")
  }

  /// 실제 지출이 없으면 추천 예상 금액으로 대신하지 않는다.
  ///
  /// - Parameter item: 선택한 실행의 완료 입력이다.
  /// - Returns: 도보를 제외한 분과 실제 지출을 표시할 문구다.
  func detail(for item: ActivityCompletion) -> String {
    /// 무료와 미입력을 구분한 금액이다.
    let cost = item.actualCostKRW.map { $0 == 0 ? "무료" : "\($0.formatted())원" }
    return "\(item.actualMinutes)분 · \(cost ?? "지출 미입력")"
  }
}
