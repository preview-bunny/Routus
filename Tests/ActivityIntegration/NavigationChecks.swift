import Foundation

/// 실제 결정·편집·재확인·취소 모델을 같은 파일과 가상 알림 센터에서 실행한다.
extension IntegrationChecks {
  /// 설정 화면부터 진행 카드까지 한 실행의 예약이 한 건만 유지되는지 확인한다.
  ///
  /// - Parameters:
  ///   - folder: 실제 앱과 분리된 임시 폴더다.
  ///   - place: 추천 활동이 포함된 장소다.
  ///   - center: 검색 기준점이다.
  ///   - start: 응답에 사용된 고정 시각이다.
  /// - Throws: 저장 또는 예상하지 못한 상태 변경 오류를 전달한다.
  static func checkNavigation(
    folder: URL,
    place: Place,
    center: Coordinate,
    start: Date
  ) async throws {
    /// 저장한 활동을 다시 읽을 임시 파일이다.
    let file = folder.appendingPathComponent("navigation.json")
    /// 테스트용 저장소다.
    let store = try FileActivityStore(fileURL: file)
    /// 기기 알림 요청을 관찰할 대역이다.
    let device = TestCenter()
    /// 첫 결정과 안내 시각을 고정한다.
    let date = start
    /// 마감은 최초 기준에서 45분 뒤다.
    let deadline = start.addingTimeInterval(2700)
    /// 앱에서 사용하는 예약 구현이다.
    let service = LocalActivityNotificationService(center: device, now: { date })
    /// 실제 화면에 연결할 모델이다.
    let model = ActivityNavigationModel(store: store, notifications: service, now: { date })

    /// 5분 거리에 있는 활동이다.
    let plan = try await self.plan(place: place, center: center, deadline: deadline, seconds: 300)

    /// 알림 설정을 열기 전에는 저장소가 비어 있다.
    let draft = try model.decision(
      place: place,
      at: date,
      schedule: .init(
        origin: plan.origin,
        estimated: false,
        timing: plan.timing(departureAt: date)
      )
    )

    precondition(store.activeExecution() == nil && device.dates.isEmpty)

    do {
      _ = try await draft.save(at: date.addingTimeInterval(301))

      preconditionFailure("마감 초과 저장")
    } catch ActivityDecisionViewModel.Issue.expired {}

    _ = try await draft.save(at: date)

    guard
      let active = store.activeExecution()
    else {
      preconditionFailure("결정 누락")
    }

    /// 최초 실행과 동일한 식별자가 유지돼야 한다.
    let key = active.reminder.identifier
    precondition(device.dates == [key: start.addingTimeInterval(1500)])
    // 기존 계획을 유지하면 재확인 표시만 변경한다.
    try model.retain(active)
    precondition(store.activeExecution()?.needsReconfirmation == true)
    precondition(device.dates == [key: active.schedule.endAt])

    /// 새 경로를 승인하면 7분 도보를 한 번만 반영한다.
    let changed = try await self.plan(
      place: place,
      center: center,
      deadline: deadline,
      seconds: 420
    )

    guard
      let route = changed.route,
      case .ready(let proposal) = model.review(
        active,
        origin: changed.origin,
        route: route,
        at: date
      ),
      case .applied(_, .scheduled) = try await model.apply(proposal),
      case .superseded = try await model.apply(proposal),
      let saved = try FileActivityStore(fileURL: file).activeExecution()
    else {
      preconditionFailure("변경 승인 또는 복원 실패")
    }

    precondition(!saved.needsReconfirmation)
    precondition(device.dates == [key: start.addingTimeInterval(1620)])
    // 이미 지난 알림은 이후에 도보 시간이 다시 바뀌어도 재등록하지 않는다.
    try store.applyReminderStatus(
      "elapsed",
      executionID: saved.executionID,
      requestID: saved.reminder.requestID
    )
    guard
      let elapsed = store.activeExecution(),
      case .ready(let next) = model.review(
        elapsed,
        origin: changed.origin,
        route: route,
        at: date
      ),
      case .applied(_, .elapsed) = try await model.apply(next),
      let retained = store.activeExecution()
    else {
      preconditionFailure("지난 예약 재등록")
    }

    precondition(device.dates.isEmpty)
    // 권한이 거부돼도 활동은 보존한다.
    device.allowed = false
    /// 종료 5분 전 알림으로 변경한다.
    let edit = try model.settings(for: retained)
    edit.choice = .fiveBefore

    _ = try await edit.save(at: date)

    guard
      let denied = store.activeExecution(),
      denied.reminder.status == "denied"
    else {
      preconditionFailure("권한 거부 기록 누락")
    }

    precondition(device.dates.isEmpty && denied.schedule == saved.schedule)
    device.allowed = true
    device.fails = true
    /// 실패한 예약만 재시도한다.
    let retry = try model.settings(for: denied)

    _ = try await retry.save(at: date)

    device.fails = false

    _ = try await retry.save(at: date)

    precondition(device.dates == [key: saved.schedule.endAt.addingTimeInterval(-300)])
    // 재실행 중 기기에서 사라진 예약은 자동 발송 없이 재시도만 제공한다.
    device.dates.removeAll()

    try await model.reconcile(at: date)

    guard
      let missing = store.activeExecution(),
      missing.reminder.status == "failed",
      device.dates.isEmpty
    else {
      preconditionFailure("예약 누락 복원 실패")
    }

    /// 사용자가 직접 재시도하면 현재 실행만 한 번 예약한다.
    let recover = try model.settings(for: missing)

    _ = try await recover.save(at: date)

    guard
      let current = store.activeExecution()
    else {
      preconditionFailure("재시도 누락")
    }

    device.dates[ActivityReminder.identifier(for: UUID())] = saved.schedule.endAt

    try await model.reconcile(at: date)

    precondition(device.dates.count == 1 && device.dates[key] != nil)

    /// 직접 취소 시 파일과 예약이 함께 정리된다.
    let review = ActivityReviewViewModel(
      execution: current,
      store: store,

      cancelReminder: { await service.cancel(executionID: $0) },
      didFinish: { _ in }
    )

    try await review.cancel()

    precondition(store.activeExecution() == nil && device.dates.isEmpty)
    print("활동 결정 → 일정 유지·승인 → 복원 → 권한 거부·재시도 → 취소 통과")
  }
}
