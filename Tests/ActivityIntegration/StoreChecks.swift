import Foundation

/// ③의 파일 저장소를 사용할 때만 실행하는 ④의 경로와 예약 통합 검사다.
extension IntegrationChecks {
  /// 변경안의 저장 필드를 ③의 실행 형식으로 전달한다.
  ///
  /// - Parameters:
  ///   - schedule: 같은 실행 ID를 유지한 승인 일정이다.
  ///   - place: 테스트용 활동 장소다.
  ///   - decidedAt: 처음 활동을 결정한 시각이다.
  /// - Returns: 알림 처리 결과를 아직 기록하지 않은 실행이다.
  static func execution(
    _ schedule: Schedule,
    place: Place,
    decidedAt: Date
  ) -> ActivityExecution {
    /// 도보 재조회로 확정한 입장 범위와 마감이다.
    let timing = schedule.timing
    return ActivityExecution(
      executionID: schedule.reminder.executionID,
      placeID: place.id,
      activityID: "integration-rest",
      placeName: place.name,
      activityName: "30분 휴식",
      activityType: "rest",
      destination: place.coordinate,
      estimatedCostKRWPerPerson: place.recommendation?.estimatedCostKRWPerPerson,
      decidedAt: decidedAt,
      needsReconfirmation: false,
      schedule: .init(
        origin: schedule.origin,
        isEstimated: schedule.isEstimated,
        departureAt: timing.departureAt,
        walkingSeconds: timing.walkingSeconds,
        activitySeconds: timing.activitySeconds,
        earliestArrivalAt: timing.earliestArrivalAt,
        latestArrivalAt: timing.latestArrivalAt,
        endAt: timing.endAt,
        deadline: timing.deadline
      ),
      reminder: .init(
        requestID: schedule.requestID,
        identifier: schedule.reminder.identifier,
        mode: schedule.reminder.mode.rawValue,
        fireAt: schedule.reminder.fireAt,
        status: nil
      )
    )
  }

  /// 파일에서 복원한 값을 사용해 승인 전후의 실행과 예약 요청을 대조한다.
  ///
  /// - Parameter store: 임시 파일에 연결한 활동 저장소다.
  /// - Returns: 현재 진행 기록이 있으면 화면이 비교할 일정이다.
  static func current(_ store: FileActivityStore) -> Schedule? {
    guard
      let active = store.activeExecution(),
      let mode = ActivityReminder.Mode(rawValue: active.reminder.mode)
    else {
      return nil
    }

    /// 실제 저장소에서 읽은 시간 제약이다.
    let value = active.schedule
    return Schedule(
      requestID: active.reminder.requestID,
      destination: active.destination,
      origin: value.origin,
      isEstimated: value.isEstimated,
      timing: ActivityTiming(
        departureAt: value.departureAt,
        walkingSeconds: value.walkingSeconds,
        activitySeconds: value.activitySeconds,
        earliestArrivalAt: value.earliestArrivalAt,
        latestArrivalAt: value.latestArrivalAt,
        deadline: value.deadline
      ),
      reminder: ActivityReminder(
        executionID: active.executionID,
        mode: mode,
        endAt: value.endAt,
        deadline: value.deadline,
        customFireAt: active.reminder.fireAt
      )
    )
  }

  /// 도보 5분, 12분, 7분 변경과 저장 후 재실행, 직접 완료를 순서대로 검증한다.
  ///
  /// - Parameters:
  ///   - folder: 검사 후 지워지는 임시 디렉터리다.
  ///   - place: 공통 사례의 목적지다.
  ///   - center: 검색 기준 좌표다.
  ///   - start: 서울 시각 오후 2시인 공통 사례 시작 시각이다.
  /// - Throws: 테스트 대상의 예상하지 못한 저장 또는 경로 오류를 전달한다.
  static func checkStore(folder: URL, place: Place, center: Coordinate, start: Date) async throws {
    /// 통합 명세의 별도 30분 활동은 14시 5분에 결정한다.
    let departure = start.addingTimeInterval(300)
    /// 마감은 14시 45분이다.
    let deadline = start.addingTimeInterval(2_700)

    /// 도보 5분, 현장 30분으로 14시 40분에 종료하는 최초 일정이다.
    let timing = ActivityTiming(
      departureAt: departure,
      walkingSeconds: 300,
      activitySeconds: 1_800,
      earliestArrivalAt: nil,
      latestArrivalAt: departure.addingTimeInterval(600),
      deadline: deadline
    )

    /// 같은 실행의 여러 알림 요청을 구분한다.
    let id = UUID()

    /// 저장 후 재조회할 최초 계획이다.
    let original = Schedule(
      requestID: UUID(),
      destination: place.coordinate,
      origin: center,
      isEstimated: true,
      timing: timing,
      reminder: ActivityReminder(executionID: id, endAt: timing.endAt, deadline: deadline)
    )

    /// 개인 기록이 없는 임시 파일이다.
    let file = folder.appendingPathComponent("integration.json")
    /// 처음 실행한 앱에서 사용하는 실제 파일 저장소다.
    let store = try FileActivityStore(fileURL: file)
    try store.replace(self.execution(original, place: place, decidedAt: departure), replacing: nil)
    /// 파일 저장과 구분되는 모의 기기 예약 상태다.
    let device = TestCenter()
    /// 실제 기기 전송만 대체한 알림 서비스다.
    let notifications = LocalActivityNotificationService(center: device, now: { departure })

    /// 최초 알림의 등록 결과다.
    let first = await notifications.schedule(original.reminder, executionID: id)

    try store.applyReminderStatus(first.rawValue, executionID: id, requestID: original.requestID)
    /// 기존 저장 일정의 제약으로 새 경로를 검사한다.
    let scheduler = ActivityRouteRescheduler(notifications: notifications, now: { departure })

    /// 도보 12분은 마감을 2분 넘긴다.
    let late = try await self.plan(place: place, center: center, deadline: deadline, seconds: 720)

    guard
      case .blocked(let over) = scheduler.review(
        previous: original,
        plan: late,
        departureAt: departure
      )
    else {
      preconditionFailure("저장 일정의 마감 초과를 놓침")
    }

    precondition(over.remainingSeconds == -120 && self.current(store) == original)
    precondition(device.dates == [original.reminder.identifier: start.addingTimeInterval(2_400)])

    do {
      try store.replace(
        self.execution(original, place: place, decidedAt: departure),
        replacing: UUID()
      )
      preconditionFailure("잘못된 이전 실행 ID로 교체됨")
    } catch FileActivityStore.StoreError.staleExecution {}

    /// 교체 거절 시 이전 일정과 기기 알림이 함께 남아야 한다.
    let preserved = try FileActivityStore(fileURL: file)
    precondition(self.current(preserved) == original)
    precondition(device.dates == [original.reminder.identifier: timing.endAt])

    /// 도보 7분으로 줄어든 경로는 승인할 수 있다.
    let shorter = try await self.plan(
      place: place,
      center: center,
      deadline: deadline,
      seconds: 420
    )

    guard
      case .ready(let proposal) = scheduler.review(
        previous: original,
        plan: shorter,
        departureAt: departure
      )
    else {
      preconditionFailure("새 경로 승인 불가")
    }

    device.fails = true

    /// 새 요청을 저장한 뒤 실제 등록 결과를 저장소에 전달한다.
    let outcome = try await scheduler.apply(
      proposal,
      approved: true,
      current: { self.current(store) },
      save: { try store.update(self.execution($0, place: place, decidedAt: departure)) }
    )

    guard
      case .applied(_, .failed) = outcome
    else {
      preconditionFailure("알림 실패 상태 누락")
    }

    try store.applyReminderStatus(
      ReminderStatus.failed.rawValue,
      executionID: id,
      requestID: proposal.updated.requestID
    )
    /// 예약만 실패해도 승인된 새 일정은 디스크에 남는다.
    let failed = try FileActivityStore(fileURL: file)
    precondition(self.current(failed) == proposal.updated && device.dates.isEmpty)
    guard
      var retry = failed.activeExecution(),
      retry.reminder.status == "failed"
    else {
      preconditionFailure("예약 실패로 진행 기록 유실")
    }

    /// 같은 실행 ID를 유지하고 재시도 요청 ID만 바꾼다.
    let requestID = UUID()
    retry.reminder = .init(
      requestID: requestID,
      identifier: retry.reminder.identifier,
      mode: retry.reminder.mode,
      fireAt: retry.reminder.fireAt,
      status: nil
    )
    try failed.update(retry)
    device.fails = false

    /// 새 요청의 성공 이후 늦게 도착한 이전 실패가 기록되지 않아야 한다.
    let result = await notifications.schedule(proposal.updated.reminder, executionID: id)

    try failed.applyReminderStatus(result.rawValue, executionID: id, requestID: requestID)

    do {
      try failed.applyReminderStatus(
        "failed",
        executionID: id,
        requestID: proposal.updated.requestID
      )
      preconditionFailure("이전 예약 응답이 최신 상태를 덮어씀")
    } catch FileActivityStore.StoreError.staleReminder {}

    /// 앱 재실행처럼 새 인스턴스로 파일을 다시 읽는다.
    let restored = try FileActivityStore(fileURL: file)
    guard
      let active = restored.activeExecution()
    else {
      preconditionFailure("진행 기록 누락")
    }

    precondition(restored.activeExecution()?.reminder.requestID == requestID)
    precondition(self.current(restored)?.timing == proposal.updated.timing)
    precondition(active.reminder.status == "scheduled")
    precondition(active.reminder.fireAt == active.schedule.endAt)
    precondition(device.dates == [active.reminder.identifier: start.addingTimeInterval(2_520)])
    precondition(restored.records().isEmpty)
    guard
      let completion = ActivityCompletion(
        executionID: id,
        completedAt: active.schedule.endAt,
        actualMinutes: 30,
        actualCostKRW: 0,
        rating: .good
      )
    else {
      preconditionFailure("완료 입력 오류")
    }

    try restored.complete(completion)

    await notifications.cancel(executionID: id)

    do {
      try restored.complete(completion)
      preconditionFailure("완료 기록 중복")
    } catch FileActivityStore.StoreError.staleExecution {}

    /// 완료 후 다시 열어 진행 해제와 무료 기록을 확인한다.
    let finished = try FileActivityStore(fileURL: file)
    /// 완료 통계는 한 번만 반영한다.
    let summary = finished.monthlySummary(containing: deadline)
    precondition(finished.activeExecution() == nil && finished.records().count == 1)
    precondition(summary.completedCount == 1 && summary.freeCount == 1 && device.dates.isEmpty)
    print("③ 저장소 연동 통과 · 14:40 유지 → 14:42 교체 → 복원 → 직접 완료 한 건 및 예약 해제")
  }
}
