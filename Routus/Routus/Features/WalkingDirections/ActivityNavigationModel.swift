import Foundation

/// 활동 저장소와 도보 일정 변경, 알림 예약을 한 실행 단위로 연결한다.
@MainActor
final class ActivityNavigationModel {
  /// 활동을 저장하고 복원할 파일 저장소다.
  let store: FileActivityStore
  /// 동일 실행의 예약과 취소를 순서대로 처리한다.
  let notifications: any ActivityNotificationService
  /// 승인된 도보 일정만 저장한다.
  private let scheduler: ActivityRouteRescheduler
  /// 저장 또는 예약 상태 변경 후 진행 표시를 갱신한다.
  var onChange: (() -> Void)?

  /// 같은 저장소와 알림 대기열을 모든 화면에서 사용한다.
  ///
  /// - Parameters:
  ///   - store: 실제 또는 테스트용 저장소다.
  ///   - notifications: 기기 예약을 처리하는 서비스다.
  ///   - now: 승인 직전에 확인할 현재 시각이다.
  init(
    store: FileActivityStore,
    notifications: any ActivityNotificationService,
    now: @escaping () -> Date = Date.init
  ) {
    self.store = store
    self.notifications = notifications
    self.scheduler = ActivityRouteRescheduler(notifications: notifications, now: now)
  }

  /// 앱이 종료된 동안 사라진 예약은 자동 발송하지 않고 재시도 상태로 복원한다.
  ///
  /// - Parameter date: 복원을 시작한 시각이다.
  /// - Throws: 복원한 알림 상태를 저장하지 못하면 오류를 전달한다.
  func reconcile(at date: Date) async throws {
    /// 조회를 기다리는 동안 새로 저장한 활동과 구별한다.
    let original = self.store.activeExecution()

    /// 기기에 남은 활동 예약만 조회하며 권한을 요청하지 않는다.
    let pending = await self.notifications.pendingIdentifiers()

    guard self.store.activeExecution() == original else { return }

    for identifier in pending where identifier != original?.reminder.identifier {
      guard
        identifier.hasPrefix(ActivityReminder.prefix),
        let id = UUID(uuidString: String(identifier.dropFirst(ActivityReminder.prefix.count))),
        self.store.activeExecution()?.executionID != id
      else {
        continue
      }

      await self.notifications.cancel(executionID: id)
    }
    guard
      let active = original,
      self.store.activeExecution() == active,
      let reminder = active.routeSchedule?.reminder
    else {
      return
    }

    /// 지난 알림이나 끄기를 선택한 활동은 대기열에서 제거한다.
    let status: ReminderStatus
    if let blocked = reminder.blockingStatus(at: date) {
      status = blocked
    } else if active.reminder.status == "elapsed" {
      status = .elapsed
    } else if pending.contains(reminder.identifier) {
      status = .scheduled
    } else {
      status = active.reminder.status == "denied" ? .denied : .failed
    }
    if status != .scheduled && pending.contains(reminder.identifier) {
      await self.notifications.cancel(executionID: active.executionID)
    }
    guard
      active.reminder.status != status.rawValue,
      self.store.activeExecution() == active
    else {
      return
    }

    try self.store.applyReminderStatus(
      status.rawValue,
      executionID: active.executionID,
      requestID: active.reminder.requestID
    )
    self.onChange?()
  }

  /// 실제 또는 사용자가 확인한 추정 일정으로 새 활동을 준비한다.
  ///
  /// - Parameters:
  ///   - place: 사용자가 선택한 추천 장소다.
  ///   - date: 결정 버튼을 누른 시각이다.
  ///   - schedule: 입장과 마감을 확인한 일정이다.
  /// - Returns: 아직 저장하지 않은 알림 설정 모델이다.
  /// - Throws: 추천 식별자나 저장 상태가 유효하지 않으면 오류를 전달한다.
  func decision(
    place: Place,
    at date: Date,
    schedule: ActivityExecution.Schedule
  ) throws -> ActivityDecisionViewModel {
    guard
      let item = place.recommendation,
      let id = item.activityID,
      !id.isEmpty,
      let type = item.activityType,
      !type.isEmpty
    else {
      throw ActivityDecisionViewModel.Issue.changed
    }

    /// 교체 승인 전까지 기존 실행과 구분할 신규 ID다.
    let executionID = UUID()
    return try self.settings(for: ActivityExecution(
      executionID: executionID,
      placeID: place.id,
      activityID: id,
      placeName: place.name,
      activityName: item.activityName,
      activityType: type,
      destination: place.coordinate,
      estimatedCostKRWPerPerson: item.estimatedCostKRWPerPerson,
      decidedAt: date,
      needsReconfirmation: false,
      schedule: schedule,
      reminder: .init(
        requestID: UUID(),
        identifier: ActivityReminder.identifier(for: executionID),
        mode: "end",
        fireAt: schedule.endAt
      )
    ))
  }

  /// 신규 결정과 기존 알림 편집에 같은 예약 절차를 연결한다.
  ///
  /// - Parameter execution: 저장할 활동 또는 편집할 최신 실행이다.
  /// - Returns: 저장 성공 후에만 기존 예약을 취소하는 설정 모델이다.
  /// - Throws: 진행 중인 활동 조회 오류를 전달한다.
  func settings(for execution: ActivityExecution) throws -> ActivityDecisionViewModel {
    try ActivityDecisionViewModel(
      draft: execution,
      services: .init(
        store: self.store,
        cancel: { [notifications] in await notifications.cancel(executionID: $0) },
        schedule: { [notifications] value in
          guard
            let reminder = value.routeSchedule?.reminder
          else {
            return "failed"
          }

          return await notifications.schedule(reminder, executionID: value.executionID).rawValue
        },
        didChange: { [weak self] _ in self?.onChange?() }
      ),
      canStart: { execution.schedule.timing(at: $0).isFeasible }
    )
  }

  /// 도착지가 진행 장소인 경우에만 기존 계획과 실제 경로를 비교한다.
  ///
  /// - Parameters:
  ///   - active: 안내를 요청한 순간의 활동이다.
  ///   - origin: 실제 출발 좌표다.
  ///   - route: 안내에 재사용할 도보 경로다.
  ///   - date: 출발 기준 시각이다.
  /// - Returns: 실제 안내 가능 여부와 변경안이다.
  func review(
    _ active: ActivityExecution,
    origin: Coordinate,
    route: WalkingRoute,
    at date: Date
  ) -> ActivityRouteRescheduler.Review {
    guard
      let previous = active.routeSchedule
    else {
      return .needsRoute
    }

    return self.scheduler.review(
      previous: previous,
      origin: origin,
      route: route,
      departureAt: date
    )
  }

  /// 안내가 불가능하거나 변경을 거절한 경우 기존 예약은 그대로 둔다.
  ///
  /// - Parameter active: 비교에 사용한 활동이다.
  /// - Throws: 저장에 실패하면 오류를 전달한다.
  func retain(_ active: ActivityExecution) throws {
    guard self.store.activeExecution() == active else { return }

    /// 종료 예정과 알림 정보는 그대로 유지한다.
    var retained = active
    retained.needsReconfirmation = true
    try self.store.update(retained)
    self.onChange?()
  }

  /// 동의한 변경만 반영하고 동일한 요청의 예약 결과만 기록한다.
  ///
  /// - Parameter proposal: 종료 시각을 안내하고 승인받은 변경안이다.
  /// - Returns: 예약 결과 또는 변경이 불가능한 이유다.
  /// - Throws: 일정이나 상태를 기록하지 못하면 오류를 전달한다.
  func apply(
    _ proposal: ActivityRouteRescheduler.Proposal
  ) async throws -> ActivityRouteRescheduler.Outcome {
    defer { self.onChange?() }

    /// 저장 전에 원본을 비교하고 저장 후에는 새 요청을 비교한다.
    let outcome = try await self.scheduler.apply(
      proposal,
      approved: true,
      alreadyElapsed: self.store.activeExecution()?.reminder.status == "elapsed",
      current: { self.store.activeExecution()?.routeSchedule },
      save: { value in
        guard
          var active = self.store.activeExecution()
        else {
          throw ActivityDecisionViewModel.Issue.changed
        }

        active.schedule = .init(origin: value.origin, estimated: false, timing: value.timing)
        active.needsReconfirmation = false
        active.reminder = .init(
          requestID: value.requestID,
          identifier: value.reminder.identifier,
          mode: value.reminder.mode.rawValue,
          fireAt: value.reminder.fireAt
        )
        try self.store.update(active)
      }
    )

    if case .applied(_, let status) = outcome {
      try self.store.applyReminderStatus(
        status.rawValue,
        executionID: proposal.updated.reminder.executionID,
        requestID: proposal.updated.requestID
      )
    }
    return outcome
  }
}

/// 저장된 일정의 시간 제약을 도보 판정과 공유한다.
extension ActivityExecution.Schedule {
  /// 표시용 분 반올림 없이 초 단위로 저장한다.
  ///
  /// - Parameters:
  ///   - origin: 일정을 계산한 출발지다.
  ///   - estimated: 지역 기준 추정 사용 여부다.
  ///   - timing: 출발 시각과 활동 시간 판정이다.
  init(origin: Coordinate, estimated: Bool, timing: ActivityTiming) {
    self.init(
      origin: origin,
      isEstimated: estimated,
      departureAt: timing.departureAt,
      walkingSeconds: timing.walkingSeconds,
      activitySeconds: timing.activitySeconds,
      earliestArrivalAt: timing.earliestArrivalAt,
      latestArrivalAt: timing.latestArrivalAt,
      endAt: timing.endAt,
      deadline: timing.deadline
    )
  }

  /// 기존 마감과 입장 조건을 새 출발 시각에 적용한다.
  ///
  /// - Parameter date: 출발할 시각이다.
  /// - Returns: 도착과 종료 시각 및 위반 여부다.
  func timing(at date: Date) -> ActivityTiming {
    ActivityTiming(
      departureAt: date,
      walkingSeconds: self.walkingSeconds,
      activitySeconds: self.activitySeconds,
      earliestArrivalAt: self.earliestArrivalAt,
      latestArrivalAt: self.latestArrivalAt,
      deadline: self.deadline
    )
  }
}

/// 저장한 실행을 재검증할 때 실제 예약 요청 ID와 직접 지정 시각을 유지한다.
extension ActivityExecution {
  /// 이전 요청과 새 요청을 대조하는 도보 일정이다.
  var routeSchedule: ActivityRouteRescheduler.Schedule? {
    guard
      let mode = ActivityReminder.Mode(rawValue: self.reminder.mode)
    else {
      return nil
    }

    return .init(
      requestID: self.reminder.requestID,
      destination: self.destination,
      origin: self.schedule.origin,
      isEstimated: self.schedule.isEstimated,
      timing: self.schedule.timing(at: self.schedule.departureAt),
      reminder: ActivityReminder(
        executionID: self.executionID,
        mode: mode,
        endAt: self.schedule.endAt,
        deadline: self.schedule.deadline,
        customFireAt: self.reminder.fireAt
      )
    )
  }
}
