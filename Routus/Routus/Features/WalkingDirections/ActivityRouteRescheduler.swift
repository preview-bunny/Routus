import Foundation

/// 진행 중인 활동의 길찾기를 시작할 때만 일정과 알림 변경을 제안한다.
///
/// 지도 이동, 도착, 안내 종료에서는 호출하지 않는다. 저장과 화면 전환은 담당 화면이 연결한다.
@MainActor
final class ActivityRouteRescheduler {
  /// 저장소에서 읽은 실행과 예약 버전이며, 승인 후에만 새 값으로 교체한다.
  struct Schedule: Equatable {
    /// 같은 실행에서 알림을 편집하거나 재시도할 때마다 바뀌는 요청 ID다.
    let requestID: UUID
    /// 실제 활동의 목적지다.
    let destination: Coordinate
    /// 저장된 출발지 또는 승인할 현재 위치다.
    let origin: Coordinate
    /// 검색 기준점의 추정 여부다. 승인한 실제 경로에는 거짓을 저장한다.
    let isEstimated: Bool
    /// 고정된 마감과 승인된 출발 시각을 포함한 시간 판정이다.
    let timing: ActivityTiming
    /// 실행 ID와 마지막으로 선택한 알림 방식이다.
    let reminder: ActivityReminder
  }

  /// 사용자에게 비교해 보여줄 일정과 실제 안내에 사용할 경로다.
  struct Proposal {
    /// 변경 전 저장된 일정이다.
    let previous: Schedule
    /// 변경 후 저장할 일정이다.
    let updated: Schedule
    /// 현재 위치에서 활동 장소까지 재조회한 도보 경로다.
    let route: WalkingRoute

    /// 종료 예정이 달라지면 전후 시각을 보여주고 동의를 받아야 한다.
    var requiresConfirmation: Bool {
      self.previous.timing.endAt != self.updated.timing.endAt
    }
  }

  /// 변경을 확정하기 전의 검사 결과다.
  enum Review {
    /// 현재 위치나 실제 경로가 없거나 활동 목적지가 다르므로 재조회한다.
    case needsRoute
    /// 짧은 활동 또는 기존 계획 유지를 제안하고 새 안내는 시작하지 않는다.
    case blocked(ActivityTiming)
    /// 변경 전후를 확인할 수 있는 실제 경로다.
    case ready(Proposal)
  }

  /// 저장소와 지도 화면이 반영할 최종 상태다.
  enum Outcome {
    /// 기존 일정과 예약을 유지하고 출발지 기준 재확인 필요를 표시한다.
    case needsReconfirmation
    /// 사용자가 확인하는 동안 출발 가능 시간이 지났다.
    case blocked(ActivityTiming)
    /// 다른 실행으로 바뀌었거나 더 최근 요청이 있어 결과를 적용하지 않는다.
    case superseded
    /// 저장을 마쳤다. 알림 실패나 거부와 무관하게 새 일정을 유지한다.
    case applied(route: WalkingRoute, status: ReminderStatus)
  }

  /// 다른 예약 작업과 순서를 공유하는 기기 알림 서비스다.
  private let notifications: any ActivityNotificationService
  /// 저장 직전 실제 출발 가능 여부를 다시 확인할 시계다.
  private let now: () -> Date

  /// 같은 승인 버튼의 중복 처리를 막는 요청 ID 집합이다.
  private var pending: Set<UUID> = []

  /// 일정 저장 후 사용할 알림 서비스와 검증 시계를 설정한다.
  ///
  /// - Parameters:
  ///   - notifications: 앱에서 공유하는 활동 알림 서비스다.
  ///   - now: 저장 직전 현재 시각을 제공하는 함수다.
  init(notifications: any ActivityNotificationService, now: @escaping () -> Date = Date.init) {
    self.notifications = notifications
    self.now = now
  }

  /// 새 경로의 도보 시간만 반영하고 기존 활동의 입장 범위와 마감을 유지한다.
  ///
  /// - Parameters:
  ///   - previous: 현재 진행 중인 저장 일정이다.
  ///   - plan: 상세에서 재조회한 출발지와 경로다.
  ///   - departureAt: 이번 출발 시각이다.
  /// - Returns: 경로 재조회, 시간 초과 또는 사용자에게 보여줄 변경안이다.
  func review(
    previous: Schedule,
    plan: ActivityRoutePlan,
    departureAt: Date
  ) -> Review {
    guard
      !plan.isEstimated,
      let route = plan.route,
      plan.destination == previous.destination
    else {
      return .needsRoute
    }

    // 기존 활동 시간과 원래 마감 시각은 그대로 유지한다.
    return self.review(
      previous: previous,
      origin: plan.origin,
      route: route,
      departureAt: departureAt
    )
  }

  /// 미리보기와 동일한 도보 경로로 일정 변경을 검토한다.
  ///
  /// - Parameters:
  ///   - previous: 저장된 실행과 알림 정보다.
  ///   - origin: 확인된 현재 위치다.
  ///   - route: 도착지를 대조한 실제 도보 경로다.
  ///   - departureAt: 안내를 시작하려는 시각이다.
  /// - Returns: 확인이 필요한 변경안 또는 차단 사유다.
  func review(
    previous: Schedule,
    origin: Coordinate,
    route: WalkingRoute,
    departureAt: Date
  ) -> Review {
    guard
      route.expectedTravelTimeSeconds > 0,
      route.coordinates.count >= 2,
      route.driving == nil,
      route.transit == nil
    else {
      return .needsRoute
    }

    /// 현재 위치에서 다시 계산한 도착과 종료 시각이다.
    let timing = self.timing(
      basedOn: previous.timing,
      departureAt: departureAt,
      walkingSeconds: route.expectedTravelTimeSeconds
    )

    guard
      timing.isFeasible
    else {
      return .blocked(timing)
    }

    /// 종료 기준만 이동하며 마감과 직접 지정 시각은 기존 기준을 유지한다.
    let reminder = ActivityReminder(
      executionID: previous.reminder.executionID,
      mode: previous.reminder.mode,
      endAt: timing.endAt,
      deadline: timing.deadline,
      customFireAt: previous.reminder.fireAt
    )

    /// 기존 실행 ID는 유지하고 새 알림 응답을 구별할 요청 ID만 발급한다.
    let updated = Schedule(
      requestID: UUID(),
      destination: previous.destination,
      origin: origin,
      isEstimated: false,
      timing: timing,
      reminder: reminder
    )

    return .ready(Proposal(previous: previous, updated: updated, route: route))
  }

  /// 변경에 동의하면 저장에 성공한 다음 같은 실행의 예약 한 건을 교체한다.
  ///
  /// - Parameters:
  ///   - proposal: 사용자가 확인한 변경 전후 일정이다.
  ///   - approved: 종료 시각이 바뀐 경우 사용자가 동의했는지 나타낸다.
  ///   - alreadyElapsed: 앞선 일정 변경에서 이미 지난 알림을 해제했는지 나타낸다.
  ///   - current: 저장소에서 최신 실행과 요청 ID를 포함한 일정을 읽는다.
  ///   - save: 새 일정과 요청 ID를 함께 저장하고 재확인 표시를 해제한다.
  /// - Returns: 최신 요청에 한해서만 지도에 반영할 경로와 예약 결과를 제공한다.
  /// - Throws: 저장소 읽기 또는 쓰기가 실패하면 오류를 전달한다.
  func apply(
    _ proposal: Proposal,
    approved: Bool,
    alreadyElapsed: Bool = false,
    current: () throws -> Schedule?,
    save: (Schedule) throws -> Void
  ) async throws -> Outcome {
    /// 승인과 예약 결과를 연결하는 요청 ID다.
    let id = proposal.updated.requestID
    guard
      !self.pending.contains(id),
      try current() == proposal.previous
    else {
      return .superseded
    }

    if proposal.requiresConfirmation && !approved {
      return .needsReconfirmation
    }

    /// 확인 중 흐른 시간은 저장 가능 여부에만 반영하고 승인한 종료 시각은 고정한다.
    let updated = proposal.updated

    /// 마감과 입장 조건이 여전히 유효한지 확인한다.
    let check = self.timing(
      basedOn: updated.timing,
      departureAt: max(self.now(), updated.timing.departureAt),
      walkingSeconds: updated.timing.walkingSeconds
    )

    guard
      check.isFeasible
    else {
      return .blocked(check)
    }

    self.pending.insert(id)
    defer { self.pending.remove(id) }
    try save(updated)

    /// 이미 지난 예약은 새 종료 시각이 미래가 되어도 다시 울리지 않게 한다.
    let reminder = updated.reminder
    /// 새 예약을 요청하기 직전에 원래 시각의 경과 여부를 검사한다.
    let status: ReminderStatus
    if alreadyElapsed || proposal.previous.reminder.blockingStatus(at: self.now()) == .elapsed {
      await self.notifications.cancel(executionID: reminder.executionID)

      status = .elapsed
    } else {
      status = await self.notifications.schedule(reminder, executionID: reminder.executionID)
    }
    guard
      try current() == updated
    else {
      return .superseded
    }

    return .applied(route: proposal.route, status: status)
  }

  /// 출발 시각과 도보 시간 이외의 조건은 기존 계획을 사용한다.
  ///
  /// - Parameters:
  ///   - original: 활동이 확정된 시점의 시간 제약이다.
  ///   - departureAt: 재검증할 출발 시각이다.
  ///   - walkingSeconds: 실제 경로의 편도 도보 시간(초)이다.
  /// - Returns: 공통 계산기로 확인할 일정이다.
  private func timing(
    basedOn original: ActivityTiming,
    departureAt: Date,
    walkingSeconds: Int
  ) -> ActivityTiming {
    ActivityTiming(
      departureAt: departureAt,
      walkingSeconds: walkingSeconds,
      activitySeconds: original.activitySeconds,
      earliestArrivalAt: original.earliestArrivalAt,
      latestArrivalAt: original.latestArrivalAt,
      deadline: original.deadline
    )
  }
}
