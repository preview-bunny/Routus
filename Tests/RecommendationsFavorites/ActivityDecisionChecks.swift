import Foundation

/// 알림을 실제로 예약하지 않고 저장 시점과 호출 순서를 확인한다.
extension FavoritesChecks {
  /// 마감 경계와 교체 동의, 재시도 및 늦은 예약 응답을 검사한다.
  ///
  /// - Parameter directory: 테스트 전용 저장 경로다.
  /// - Throws: 예상하지 못한 저장 오류가 발생하면 전달한다.
  static func checkDecision(in directory: URL) async throws {
    /// 기존 실행을 보존할 저장소다.
    let store = try FileActivityStore(fileURL: directory.appendingPathComponent("decision.json"))
    /// 현재 일정과 예약이 있는 실행이다.
    let previous = self.execution()
    /// 사용자가 새로 선택한 활동이다.
    let next = self.execution()
    /// 선택 시각부터 10분이 남은 상황이다.
    let now = next.decidedAt
    try store.replace(previous, replacing: nil)
    /// 등록 및 취소 순서다.
    var events = [String]()
    /// 첫 시도는 실패하고 재시도는 성공한다.
    var result = "failed"

    /// 기기 알림에 접근하지 않는 테스트용 동작이다.
    let services = ActivityDecisionViewModel.Services(
      store: store,
      cancel: { _ in events.append("cancel") },
      schedule: { execution in
        precondition(store.activeExecution() == execution)
        /// 기기 예약을 실행 단위로 구분하는 공통 식별자다.
        let identifier = "routus.activity." + execution.executionID.uuidString
        precondition(execution.reminder.identifier == identifier)
        events.append("schedule")
        return result
      },
      didChange: { _ in events.append("saved") }
    )

    /// 마감 검사를 통과할 수 있는 새 결정이다.
    let model = try ActivityDecisionViewModel(
      draft: next,
      services: services,
      canStart: { $0 <= now.addingTimeInterval(300) }
    )

    precondition(model.choice == .end && model.allows(.end, at: now))
    precondition(!model.allows(.tenBefore, at: now))
    precondition(model.allows(.fiveBefore, at: now))
    precondition(model.allows(.deadlineFiveBefore, at: now))
    model.customDate = next.schedule.deadline
    precondition(model.allows(.custom, at: now))
    model.customDate = next.schedule.deadline.addingTimeInterval(1)
    precondition(!model.allows(.custom, at: now))
    model.customDate = now
    precondition(!model.allows(.custom, at: now))

    do {
      _ = try await model.save(at: now)

      fatalError("동의 없는 교체")
    } catch ActivityDecisionViewModel.Issue.changed {}

    do {
      _ = try await model.save(at: now.addingTimeInterval(301), replacing: previous.executionID)

      fatalError("저장 직전 마감 초과")
    } catch ActivityDecisionViewModel.Issue.expired {}

    precondition(store.activeExecution() == previous && events.isEmpty)

    /// 저장 후에만 이전 예약을 취소한다.
    let failed = try await model.save(at: now, replacing: previous.executionID)

    precondition(failed == "failed" && store.activeExecution()?.executionID == next.executionID)
    precondition(events == ["saved", "cancel", "schedule", "saved"])
    /// 동일 실행에 대한 예약 재시도다.
    let firstRequest = model.saved?.reminder.requestID
    result = "scheduled"

    /// 저장을 다시 시도한 뒤의 활동 정보다.
    let retried = try await model.save(at: now)

    precondition(retried == "scheduled" && model.saved?.reminder.requestID != firstRequest)

    do {
      _ = try await model.save(at: now)

      fatalError("중복 저장")
    } catch ActivityDecisionViewModel.Issue.duplicate {}

    /// 기존 실행에서 알림만 끄고 종료 시각을 유지한다.
    let edit = try ActivityDecisionViewModel(
      draft: store.activeExecution()!,
      services: services,
      canStart: { _ in false }
    )

    events = []
    edit.choice = .off

    /// 알림을 해제하고 저장한 활동 정보다.
    let off = try await edit.save(at: now)

    precondition(off == "off" && events == ["saved", "cancel"])
    precondition(store.activeExecution()?.schedule.endAt == next.schedule.endAt)

    /// 기기 권한을 거부해도 실행은 유지한다.
    let denied = try ActivityDecisionViewModel(
      draft: store.activeExecution()!,
      services: services,
      canStart: { _ in false }
    )

    denied.choice = .fiveBefore
    result = "denied"

    _ = try await denied.save(at: now)

    precondition(store.activeExecution()?.reminder.status == "denied")
    print("활동 결정·마감 경계·교체·알림 변경 및 예약 실패 재시도 검사 통과")
  }
}
