import Foundation

/// 직접 완료한 활동에서 서울 시각 기준으로 집계한 한 달의 통계다.
nonisolated struct MonthlySummary: Equatable, Sendable {
  /// 해당 월의 서울 기준 첫날 자정이다.
  let monthStart: Date
  /// 직접 완료한 실행 수다.
  let completedCount: Int
  /// 현장 활동 시간의 합계이며 단위는 분이다.
  let totalMinutes: Int
  /// 지출을 입력한 실행 수이며 무료도 포함한다.
  let expenseCount: Int
  /// 입력한 지출 합계이며 단위는 원이다. 미입력 여부는 expenseCount로 구분한다.
  let totalCostKRW: Decimal
  /// 사용자가 지출을 0원으로 입력한 횟수다.
  let freeCount: Int
  /// 전체 기록에서 최초 완료가 해당 월인 장소 수다.
  let firstVisitCount: Int
  /// 활동 유형 코드별 완료 횟수다.
  let countsByActivityType: [String: Int]

  /// 분 단위로 반올림한 평균이며 기록이 없으면 0이다.
  var averageMinutes: Int {
    guard
      self.completedCount > 0
    else {
      return 0
    }

    return Int((Double(self.totalMinutes) / Double(self.completedCount)).rounded())
  }

  /// 실행별 최신 평가 한 건과 완료 당시의 장소·유형을 받아 월별 통계를 만든다.
  ///
  /// - Parameters:
  ///   - date: 조회할 월에 속하는 시각이다.
  ///   - history: 첫 방문을 판단할 수 있도록 이전 달도 포함한 전체 완료 기록이다.
  init(
    containing date: Date,
    history: [(placeID: String, activityType: String, completion: ActivityCompletion)]
  ) {
    /// 기기 시간대가 바뀌어도 서울의 월 경계를 사용한다.
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "Asia/Seoul")!
    /// 다음 달 자정은 포함하지 않는 집계 범위다.
    let month = calendar.dateInterval(of: .month, for: date)!

    /// 이달보다 앞서 방문한 장소는 첫 방문에서 제외한다.
    let previous = Set(
      history.lazy
        .filter { $0.completion.completedAt < month.start }
        .map(\.placeID)
    )

    /// 이달에 완료한 기록만 집계한다.
    let current = history.filter { record in
      record.completion.completedAt >= month.start && record.completion.completedAt < month.end
    }

    /// 미입력을 제외하고 실제로 입력한 지출만 모은다.
    let expenses = current.compactMap { $0.completion.actualCostKRW }
    self.monthStart = month.start
    self.completedCount = current.count
    self.totalMinutes = current.reduce(0) { $0 + $1.completion.actualMinutes }
    self.expenseCount = expenses.count
    self.totalCostKRW = expenses.reduce(Decimal.zero) { $0 + Decimal($1) }
    self.freeCount = expenses.filter { $0 == 0 }.count
    self.firstVisitCount = Set(current.map(\.placeID)).subtracting(previous).count
    self.countsByActivityType = current.reduce(into: [:]) { counts, record in
      counts[record.activityType, default: 0] += 1
    }
  }
}
