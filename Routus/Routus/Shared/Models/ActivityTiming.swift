import Foundation

/// 추천 목록과 상세, 저장 직전, 경로 변경에서 같은 기준으로 활동 가능 여부를 판정한다.
///
/// 도보와 활동 시간은 검색 응답이나 경로 서비스에서 검증한 초 단위 값을 사용한다.
/// 출발 시각을 고정하므로 같은 입력을 다시 확인해도 결과가 달라지지 않는다.
nonisolated struct ActivityTiming: Equatable, Sendable {
  /// 활동을 진행할 수 없는 시간 조건이다.
  enum Violation: Equatable, Sendable {
    /// 영업을 시작하기 전에 도착한다.
    case beforeOpening
    /// 마지막 입장 또는 영업 종료를 고려한 도착 상한을 넘긴다.
    case afterLastEntry
    /// 활동을 끝낼 때 사용자의 자투리 시간이 이미 지났다.
    case afterDeadline
  }

  /// 현재 판정에 사용할 출발 시각이다.
  let departureAt: Date
  /// 출발지에서 활동 장소까지의 편도 도보 시간(초)이다.
  let walkingSeconds: Int
  /// 장소에서 활동하는 시간(초)이다.
  let activitySeconds: Int
  /// 입장을 허용하는 첫 시각이며 영업 일정이 미확인인 경우 nil이다.
  let earliestArrivalAt: Date?
  /// 서버가 영업 일정과 활동 시간을 반영해 계산한 마지막 허용 도착 시각이다.
  let latestArrivalAt: Date
  /// 사용자가 확보한 자투리 시간이 끝나는 시각이다.
  let deadline: Date

  /// 출발 시각에 편도 도보 시간을 더한 도착 예정 시각이다.
  var arrivalAt: Date {
    self.departureAt.addingTimeInterval(TimeInterval(self.walkingSeconds))
  }

  /// 도착 직후 활동을 시작했을 때의 종료 예정 시각이다.
  var endAt: Date {
    self.arrivalAt.addingTimeInterval(TimeInterval(self.activitySeconds))
  }

  /// 종료 후 마감까지 온전히 남는 초이며, 1초 미만의 초과도 음수로 표시한다.
  var remainingSeconds: Int {
    Int(self.deadline.timeIntervalSince(self.endAt).rounded(.down))
  }

  /// 경계 시각과 일치하면 허용하고 조건을 벗어나면 그 이유를 반환한다.
  ///
  /// 서버의 도착 상한에도 마감이 반영되므로 두 상한을 함께 넘기면 마감 초과로 구분한다.
  var violation: Violation? {
    if self.endAt > self.deadline {
      return .afterDeadline
    }
    if let earliest = self.earliestArrivalAt, self.arrivalAt < earliest {
      return .beforeOpening
    }
    if self.arrivalAt > self.latestArrivalAt {
      return .afterLastEntry
    }
    return nil
  }

  /// 현재 출발 기준으로 입장과 종료 조건을 모두 만족하는지 나타낸다.
  var isFeasible: Bool {
    self.violation == nil
  }
}
