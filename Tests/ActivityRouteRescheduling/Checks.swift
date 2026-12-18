import Foundation
import UserNotifications

/// 기기에 알림을 보내지 않고 저장과 예약의 순서를 관찰한다.
private final class TestCenter {
  /// 저장 또는 예약 실패를 재현한다.
  struct Failure: Error {}

  /// 변경 전후의 기기 예약 시각이다.
  var dates: [String: Date] = [:]
  /// 알림 권한을 허용할지 결정한다.
  var allowed = true
  /// 예약에 실패할지 결정한다.
  var fails = false
  /// 등록 도중 다른 실행이 들어오는 상황을 재현한다.
  var onAdd: (() -> Void)?
}

/// 실제 기기 알림 센터의 입출력을 대체한다.
extension TestCenter: ActivityNotificationCenter {
  /// 테스트가 선택한 권한을 읽는다.
  ///
  /// - Returns: 알림 허용 여부다.
  func authorize() async -> Bool {
    self.allowed
  }

  /// 실행별 한 건만 저장한다.
  ///
  /// - Parameter request: 기기용 일회성 요청이다.
  /// - Throws: 실패를 지정한 경우 등록 오류를 발생시킨다.
  func add(_ request: UNNotificationRequest) async throws {
    if self.fails { throw Failure() }
    guard let trigger = request.trigger as? UNCalendarNotificationTrigger else {
      preconditionFailure("달력 알림이 아님")
    }
    self.dates[request.identifier] = trigger.dateComponents.date
    self.onAdd?()
  }

  /// 완료된 실행의 예약을 해제한다.
  ///
  /// - Parameter identifier: 예약 ID다.
  func remove(_ identifier: String) {
    self.dates[identifier] = nil
  }

  /// 남은 예약을 확인한다.
  ///
  /// - Returns: 기기 예약 ID 목록이다.
  func pending() async -> [String] {
    Array(self.dates.keys)
  }
}

/// 기기 위치와 도보 시간을 지정한다.
private final class LocationStub {
  /// 실제 도보 출발점이다.
  var origin: Coordinate?
}

/// 위치 미확인과 성공을 재현한다.
extension LocationStub: LocationService {
  /// 모의 기기 좌표를 반환한다.
  ///
  /// - Returns: 지정한 출발점이다.
  /// - Throws: 위치 미확인을 재현하면 오류를 전달한다.
  func currentCoordinate() async throws -> Coordinate {
    guard let origin = self.origin else { throw LocationError.unavailable }
    return origin
  }
}

/// 동일한 목적지에 서로 다른 도보 시간을 전달한다.
private struct WalkingStub: Sendable {
  /// 재조회할 시간(초)이다.
  let seconds: Int
}

/// 실제 위치 기반 경로 검증기를 통과하는 도보 서비스다.
extension WalkingStub: WalkingRouteService {
  /// 두 좌표를 연결한 모의 도보 경로를 만든다.
  ///
  /// - Parameters:
  ///   - origin: 현재 위치다.
  ///   - destination: 활동 장소다.
  /// - Returns: 지정한 이동 시간을 포함하는 경로다.
  nonisolated func route(
    from origin: Coordinate,
    to destination: Coordinate
  ) async -> WalkingRoute {
    WalkingRoute(
      coordinates: [origin, destination],
      distanceMeters: 350,
      expectedTravelTimeSeconds: self.seconds
    )
  }
}

/// 통합 명세의 출발, 마감과 도보 변경을 고정 시각으로 재현한다.
@main
private enum Checks {
  /// 일정을 저장하는 팀원과 공유할 값이다.
  typealias Schedule = ActivityRouteRescheduler.Schedule

  /// 최초 출발은 서울 시각 오후 2시 5분이다.
  static let start = ISO8601DateFormatter().date(from: "2026-12-22T14:05:00+09:00")!
  /// 마감은 오후 2시 45분이다.
  static let deadline = Checks.start.addingTimeInterval(2_400)
  /// 확인한 기기 위치다.
  static let origin = Coordinate(latitude: 37.54444, longitude: 127.05611)
  /// 도보 안내를 시작할 활동 목적지다.
  static let destination = Coordinate(latitude: 37.544601, longitude: 127.055387)

  /// 기존 5분 도보와 30분 활동 일정을 만든다.
  ///
  /// - Parameter mode: 원래 선택한 알림 기준이다.
  /// - Returns: 종료 예정이 오후 2시 40분인 저장 일정이다.
  static func initial(_ mode: ActivityReminder.Mode = .end) -> Schedule {
    /// 원래 승인된 활동은 오후 2시 15분까지 입장해야 한다.
    let timing = ActivityTiming(
      departureAt: self.start,
      walkingSeconds: 300,
      activitySeconds: 1_800,
      earliestArrivalAt: nil,
      latestArrivalAt: self.start.addingTimeInterval(600),
      deadline: self.deadline
    )
    /// 직접 지정은 오후 2시 6분이다.
    let reminder = ActivityReminder(
      executionID: UUID(),
      mode: mode,
      endAt: timing.endAt,
      deadline: self.deadline,
      customFireAt: self.start.addingTimeInterval(60)
    )
    return Schedule(
      requestID: UUID(),
      destination: self.destination,
      origin: self.origin,
      isEstimated: true,
      timing: timing,
      reminder: reminder
    )
  }

  /// 실제 검증기로 재조회된 계획을 만든다.
  ///
  /// - Parameter seconds: 모의 도보 시간(초)이며 nil이면 지역 추정을 사용한다.
  /// - Returns: 비교할 출발지와 경로다.
  /// - Throws: 검증이 취소되면 오류를 전달한다.
  static func plan(_ seconds: Int?) async throws -> ActivityRoutePlan {
    /// 위치 미확인 상태에서는 추정만 돌려준다.
    let location = LocationStub()
    if seconds != nil { location.origin = self.origin }
    /// 기존 검색 결과가 진행 중인 활동의 마감을 덮어쓰지 못하도록 더 긴 시간으로 설정한다.
    let activity = Recommendation(
      activityID: "coffee",
      activityName: "커피 마시기",
      walkingDurationSeconds: 300,
      estimatedDurationSeconds: 1_800,
      totalDurationSeconds: 2_100,
      estimatedCostKRWPerPerson: nil,
      hoursVerified: false,
      latestArrivalAt: self.deadline
    )
    /// 검증 대상인 장소다.
    let place = Place(
      id: "cafe",
      name: "카페",
      category: "카페",
      coordinate: self.destination,
      distanceMeters: nil,
      details: nil,
      recommendation: activity
    )
    /// 도보 재조회와 추정 구분은 기존 검증기를 사용한다.
    let validator = ActivityRouteValidator(
      locationService: location,
      walkingService: WalkingStub(seconds: seconds ?? 300)
    )
    switch try await validator.validate(
      place: place,
      searchCenter: self.origin,
      deadline: self.deadline.addingTimeInterval(600)
    ) {
    case .verified(let plan), .requiresConfirmation(_, let plan):
      return plan
    case .requiresNewRecommendation:
      preconditionFailure("추천 시간 누락")
    }
  }

  /// 초과, 거절과 저장 실패에서는 기존 예약을 보존하며 승인한 경우만 교체한다.
  ///
  /// - Throws: 예상하지 않은 경로 조회 또는 저장 오류를 전달한다.
  static func checkChanges() async throws {
    /// 예약 목록을 관찰할 기기 대역이다.
    let center = TestCenter()
    /// 실제 예약과 동일한 일회성 달력 요청을 만든다.
    let service = LocalActivityNotificationService(center: center, now: { self.start })
    /// 사용자에게 변경 전후를 보여줄 검증기다.
    let scheduler = ActivityRouteRescheduler(notifications: service, now: { self.start })
    /// 5분 도보 기준으로 저장한 계획이다.
    let original = self.initial()
    /// 변경 전 예약 ID다.
    let key = original.reminder.identifier
    /// 처음 저장된 예약 시각이다.
    let oldDates = [key: original.timing.endAt]
    center.dates = oldDates
    /// 팀원 저장소의 현재 실행을 대체한다.
    var saved = original

    guard case .needsRoute = scheduler.review(
      previous: original,
      plan: try await self.plan(nil),
      departureAt: self.start
    ) else { preconditionFailure("추정으로 안내 시작") }
    guard case .blocked(let timing) = scheduler.review(
      previous: original,
      plan: try await self.plan(720),
      departureAt: self.start
    ) else { preconditionFailure("마감 초과 허용") }
    precondition(timing.remainingSeconds == -120 && center.dates == oldDates)
    guard case .ready(let proposal) = scheduler.review(
      previous: original,
      plan: try await self.plan(420),
      departureAt: self.start
    ) else { preconditionFailure("7분 도보 거절") }
    precondition(proposal.requiresConfirmation)
    precondition(proposal.updated.timing.endAt == self.start.addingTimeInterval(2_220))

    guard case .needsReconfirmation = try await scheduler.apply(
      proposal,
      approved: false,
      current: { saved },
      save: { saved = $0 }
    ) else { preconditionFailure("거절 무시") }
    do {
      _ = try await scheduler.apply(
        proposal,
        approved: true,
        current: { saved },
        save: { _ in throw TestCenter.Failure() }
      )
      preconditionFailure("저장 오류 누락")
    } catch is TestCenter.Failure {}
    precondition(saved == original && center.dates == oldDates)

    guard case .applied(let route, .scheduled) = try await scheduler.apply(
      proposal,
      approved: true,
      current: { saved },
      save: { saved = $0 }
    ) else { preconditionFailure("예약 교체 실패") }
    precondition(route.expectedTravelTimeSeconds == 420 && !saved.isEstimated)
    precondition(center.dates == [key: self.start.addingTimeInterval(2_220)])
    guard case .superseded = try await scheduler.apply(
      proposal,
      approved: true,
      current: { saved },
      save: { _ in preconditionFailure() }
    ) else { preconditionFailure("중복 적용") }
  }

  /// 고정 시각, 종료 기준 이동, 지난 시각과 저장 이후의 실패를 구분한다.
  ///
  /// - Throws: 모의 도보 경로를 준비하거나 일정을 저장하지 못하면 오류를 전달한다.
  static func checkReminders() async throws {
    /// 도보 7분에 종료 시각이 2분 늦춰지는 경로다.
    let plan = try await self.plan(420)
    /// 새 예약 시각을 최초 출발 후 초 단위로 표현한 기대값이다.
    let cases: [(ActivityReminder.Mode, Int?)] = [
      (.end, 2_220), (.tenBefore, 1_620), (.fiveBefore, 1_920),
      (.deadlineFiveBefore, 2_100), (.custom, 60), (.off, nil)
    ]
    for (mode, offset) in cases {
      /// 예약 교체가 실제로 반영되었는지 확인할 저장소다.
      let center = TestCenter()
      /// 권한과 트리거를 모의 센터에 연결한 서비스다.
      let service = LocalActivityNotificationService(center: center, now: { self.start })
      /// 일정 변경 처리기다.
      let scheduler = ActivityRouteRescheduler(notifications: service, now: { self.start })
      /// 모드별 기존 저장 일정이다.
      var saved = self.initial(mode)
      guard case .ready(let change) = scheduler.review(
        previous: saved,
        plan: plan,
        departureAt: self.start
      ) else { preconditionFailure("일정 비교 누락") }
      guard case .applied(_, let status) = try await scheduler.apply(
        change,
        approved: true,
        current: { saved },
        save: { saved = $0 }
      ) else { preconditionFailure("일정 적용 실패") }
      if let offset {
        precondition(status == .scheduled && center.dates.count == 1)
        precondition(center.dates.values.first == self.start.addingTimeInterval(Double(offset)))
      } else {
        precondition(status == .off && center.dates.isEmpty)
      }
    }
  }

  /// 승인 대기 중 만료와 알림 실패, 실행이 교체된 이후의 늦은 응답을 확인한다.
  ///
  /// - Throws: 경로 또는 저장 오류를 전달한다.
  static func checkRecovery() async throws {
    /// 마감까지 3분의 여유가 있는 경로다.
    let plan = try await self.plan(420)
    for expected in [ReminderStatus.denied, .failed, .elapsed, .scheduled] {
      /// 권한 거부나 예약 오류를 재현하는 센터다.
      let center = TestCenter()
      center.allowed = expected != .denied
      center.fails = expected == .failed
      /// 직접 지정 알림은 1분이 지난 시점에 만료된다.
      let now = self.start.addingTimeInterval(60)
      /// 권한과 예약 결과를 검사할 서비스다.
      let service = LocalActivityNotificationService(center: center, now: { now })
      /// 저장 직전 시각을 주입한 변경 처리기다.
      let scheduler = ActivityRouteRescheduler(notifications: service, now: { now })
      /// 다른 실행으로 바뀌거나 완료될 수 있는 현재 일정이다.
      var saved: Schedule? = self.initial(expected == .elapsed ? .custom : .end)
      guard let original = saved, case .ready(let change) = scheduler.review(
        previous: original,
        plan: plan,
        departureAt: self.start
      ) else { preconditionFailure("변경안 누락") }
      if expected == .scheduled { center.onAdd = { saved = nil } }
      /// 알림 결과와 활동 저장 성공을 따로 확인한다.
      let result = try await scheduler.apply(
        change,
        approved: true,
        current: { saved },
        save: { saved = $0 }
      )
      if expected == .scheduled {
        guard case .superseded = result else { preconditionFailure("종료한 실행에 응답 적용") }
      } else {
        guard case .applied(_, let status) = result else { preconditionFailure("새 일정 누락") }
        precondition(status == expected && saved == change.updated && center.dates.isEmpty)
      }
    }

    /// 확인하는 사이 3분 1초가 흘러 1초 초과한 상황이다.
    let late = self.start.addingTimeInterval(181)
    /// 검증을 통과하지 못하면 알림 센터를 사용하지 않는다.
    let center = TestCenter()
    /// 고정 시각을 주입한 예약 서비스다.
    let service = LocalActivityNotificationService(center: center, now: { late })
    /// 승인 시 마감이 지난 상황을 재현한다.
    let scheduler = ActivityRouteRescheduler(notifications: service, now: { late })
    /// 확인 중 유지되어야 하는 최초 일정이다.
    let original = self.initial()
    guard case .ready(let change) = scheduler.review(
      previous: original,
      plan: plan,
      departureAt: self.start
    ) else { preconditionFailure("변경안 누락") }
    guard case .blocked(let timing) = try await scheduler.apply(
      change,
      approved: true,
      current: { original },
      save: { _ in preconditionFailure("마감 초과 일정 저장") }
    ) else { preconditionFailure("마감 재검증 누락") }
    precondition(timing.remainingSeconds == -1)
  }

  /// 전체 변경 시나리오를 확인한다.
  ///
  /// - Throws: 테스트 중 발생한 예상 밖의 오류를 전달한다.
  static func main() async throws {
    try await self.checkChanges()
    try await self.checkReminders()
    try await self.checkRecovery()
    print("활동 경로 변경 통과 · 시간 초과, 기존 예약 유지, 동의 후 교체, 중복 차단")
  }
}
