import Foundation

/// 기기의 현재 시각과 시간대에 의존하지 않고 활동 시간 판정을 확인한다.
@main
private enum Checks {
  /// 서울 시각 2026년 12월 22일 14시 5분에 해당하는 고정 출발 시각이다.
  static let start = ISO8601DateFormatter().date(from: "2026-12-22T14:05:00+09:00")!

  /// 14시 45분 마감인 30분 활동을 지정한 출발 조건으로 판정한다.
  ///
  /// - Parameters:
  ///   - walking: 편도 도보 시간(초)이다.
  ///   - delay: 최초 결정 후 출발이 지연된 시간(초)이다.
  ///   - earliest: 기준 시각부터 개장까지의 시간(초)이며 미확인 시 nil이다.
  ///   - latest: 기준 시각부터 마지막 허용 도착까지의 시간(초)이다.
  /// - Returns: 고정 마감과 입장 범위를 적용한 판정이다.
  static func timing(
    walking: Int,
    delay: TimeInterval = 0,
    earliest: TimeInterval? = nil,
    latest: TimeInterval = 600
  ) -> ActivityTiming {
    return ActivityTiming(
      departureAt: self.start.addingTimeInterval(delay),
      walkingSeconds: walking,
      activitySeconds: 1_800,
      earliestArrivalAt: earliest.map { self.start.addingTimeInterval($0) },
      latestArrivalAt: self.start.addingTimeInterval(latest),
      deadline: self.start.addingTimeInterval(2_400)
    )
  }

  /// 도보 5분, 12분, 7분으로 재조회할 때 원래 판정을 보존하고 종료 시각을 검증한다.
  static func checkRouteChanges() {
    /// 도보 5분인 최초 계획은 14시 40분에 끝난다.
    let original = self.timing(walking: 300)
    precondition(original.arrivalAt == self.start.addingTimeInterval(300))
    precondition(original.endAt == self.start.addingTimeInterval(2_100))
    precondition(original.remainingSeconds == 300 && original.isFeasible)

    /// 도보 12분이면 입장 상한과 마감을 동시에 넘긴다.
    let longer = self.timing(walking: 720)
    precondition(longer.violation == .afterDeadline && !longer.isFeasible)
    precondition(longer.remainingSeconds == -120)

    /// 도보 7분인 대안은 14시 42분에 끝난다.
    let alternative = self.timing(walking: 420)
    precondition(alternative.endAt == self.start.addingTimeInterval(2_220))
    precondition(alternative.remainingSeconds == 180 && alternative.isFeasible)
    precondition(original == self.timing(walking: 300))
  }

  /// 개장, 마지막 입장, 종료 마감의 경계와 출발 지연을 확인한다.
  static func checkLimits() {
    precondition(self.timing(walking: 0).isFeasible)
    precondition(self.timing(walking: 299, earliest: 300).violation == .beforeOpening)
    precondition(self.timing(walking: 300, earliest: 300, latest: 300).isFeasible)
    precondition(self.timing(walking: 301, latest: 300).violation == .afterLastEntry)
    precondition(self.timing(walking: 599).remainingSeconds == 1)
    precondition(self.timing(walking: 600).isFeasible)
    precondition(self.timing(walking: 600).remainingSeconds == 0)
    precondition(self.timing(walking: 601).violation == .afterDeadline)
    precondition(self.timing(walking: 300, delay: 301).remainingSeconds == -1)
    precondition(self.timing(walking: 600, delay: 0.1).violation == .afterDeadline)
    precondition(self.timing(walking: 600, delay: 0.1).remainingSeconds == -1)
  }

  /// 통합 명세의 도보 300초와 현장 1,500초를 정확히 30분으로 판정한다.
  static func checkThirtyMinutes() {
    /// 도착과 종료가 각각 허용 상한에 일치하는 일정이다.
    let timing = ActivityTiming(
      departureAt: self.start,
      walkingSeconds: 300,
      activitySeconds: 1_500,
      earliestArrivalAt: nil,
      latestArrivalAt: self.start.addingTimeInterval(300),
      deadline: self.start.addingTimeInterval(1_800)
    )

    precondition(timing.endAt == timing.deadline && timing.isFeasible)
  }

  /// 모든 검사가 통과한 경우에만 성공을 출력한다.
  static func main() {
    self.checkRouteChanges()
    self.checkLimits()
    self.checkThirtyMinutes()
    print("활동 시간 판정 통과 · 경로 변경, 입장 및 마감 경계, 30분 활동")
  }
}
