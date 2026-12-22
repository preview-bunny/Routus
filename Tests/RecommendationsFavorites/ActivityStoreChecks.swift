import Foundation

/// 임시 파일에서 실행 단위의 저장과 복원을 검증한다.
extension FavoritesChecks {
  /// 같은 활동을 다시 선택해도 별도로 관리할 실행을 만든다.
  ///
  /// - Returns: 새 실행 ID와 알림 요청 ID를 가진 활동이다.
  static func execution() -> ActivityExecution {
    /// 일정의 기준 시각이다.
    let now = Date(timeIntervalSince1970: 1_800_000_000)
    /// 제자리 활동을 가정한 좌표다.
    let point = Coordinate(latitude: 37.54, longitude: 127.05)
    /// 알림과 완료를 대조할 실행 번호다.
    let id = UUID()
    return ActivityExecution(
      executionID: id,
      placeID: "cafe",
      activityID: "read",
      placeName: "카페",
      activityName: "독서",
      activityType: "rest",
      destination: point,
      estimatedCostKRWPerPerson: nil,
      decidedAt: now,
      needsReconfirmation: false,
      schedule: .init(
        origin: point,
        isEstimated: false,
        departureAt: now,
        walkingSeconds: 0,
        activitySeconds: 600,
        earliestArrivalAt: nil,
        latestArrivalAt: now.addingTimeInterval(300),
        endAt: now.addingTimeInterval(600),
        deadline: now.addingTimeInterval(900)
      ),
      reminder: .init(
        requestID: UUID(),
        identifier: id.uuidString,
        mode: "end",
        fireAt: now.addingTimeInterval(600)
      )
    )
  }

  /// 교체와 취소, 늦은 알림 응답, 중복 완료와 저장 실패를 검사한다.
  ///
  /// - Parameter directory: 테스트 전용 임시 폴더다.
  /// - Throws: 정상적인 저장이나 복원이 실패하면 전달한다.
  static func checkActivityStore(in directory: URL) throws {
    /// 테스트 전용 저장 경로다.
    let url = directory.appendingPathComponent("activities.json")
    /// 최초 실행이다.
    let first = self.execution()
    /// 같은 활동의 새 실행이다.
    let next = self.execution()
    /// 테스트할 저장소다.
    let store = try FileActivityStore(fileURL: url)
    try store.replace(first, replacing: nil)

    do {
      try store.replace(next, replacing: nil)
      fatalError("교체 동의 누락")
    } catch FileActivityStore.StoreError.staleExecution {}

    try store.replace(next, replacing: first.executionID)

    do {
      try store.cancel(executionID: first.executionID)
      fatalError("이전 실행으로 취소")
    } catch FileActivityStore.StoreError.staleExecution {}

    do {
      try store.applyReminderStatus(
        "failed",
        executionID: next.executionID,
        requestID: first.reminder.requestID
      )
      fatalError("이전 예약 응답 반영")
    } catch FileActivityStore.StoreError.staleReminder {}

    /// 재실행 시 복원한 저장소다.
    let restored = try FileActivityStore(fileURL: url)
    precondition(restored.activeExecution() == next)

    /// 무료로 완료한 활동이다.
    let completion = ActivityCompletion(
      executionID: next.executionID,
      completedAt: next.schedule.endAt,
      actualMinutes: 10,
      actualCostKRW: 0,
      rating: .good
    )!

    try restored.complete(completion)

    do {
      try restored.complete(completion)
      fatalError("중복 완료")
    } catch FileActivityStore.StoreError.staleExecution {}

    /// 완료 이후 저장된 상태다.
    let finished = try FileActivityStore(fileURL: url)
    precondition(finished.activeExecution() == nil)
    precondition(finished.records().map(\.completion) == [completion])
    try finished.replace(first, replacing: nil)
    try finished.cancel(executionID: first.executionID)
    precondition(finished.monthlySummary(containing: completion.completedAt).completedCount == 1)
    /// 파일 자리에 폴더를 만들어 쓰기 실패를 재현한다.
    let blocked = directory.appendingPathComponent("blocked")
    /// 실패해도 현재 상태를 유지해야 하는 저장소다.
    let failing = try FileActivityStore(fileURL: blocked)
    try FileManager.default.createDirectory(at: blocked, withIntermediateDirectories: false)

    do {
      try failing.replace(first, replacing: nil)
      fatalError("저장 실패를 성공 처리")
    } catch {
      precondition(failing.activeExecution() == nil)
    }

    print("활동 저장·복원·교체·취소·완료 검증 통과")
  }
}
