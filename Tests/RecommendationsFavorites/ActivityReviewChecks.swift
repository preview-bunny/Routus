import Foundation

/// 완료 입력 검증과 저장 후 예약 정리 순서를 검사한다.
extension FavoritesChecks {
  /// 임시 저장소에만 쓰고 실제 알림 서비스는 호출하지 않는다.
  ///
  /// - Parameter directory: 검사 전용 임시 폴더다.
  /// - Throws: 예상하지 못한 파일 또는 저장 오류를 전달한다.
  static func checkReview(in directory: URL) async throws {
    /// 저장 실패를 일으킬 수 있도록 별도 디렉터리를 둔다.
    let folder = directory.appendingPathComponent("review")
    /// 검증 중 보관할 원래 디렉터리다.
    let backup = directory.appendingPathComponent("review-backup")
    /// 재실행 후에도 동일한 파일을 연다.
    let url = folder.appendingPathComponent("records.json")
    /// 완료와 취소에 공통으로 사용할 저장소다.
    let store = try FileActivityStore(fileURL: url)
    /// 성공 후 해제 요청을 받은 실행 목록이다.
    var cancelled = [UUID]()
    /// 성공 후 화면에 반영한 실행 목록이다.
    var finished = [UUID]()

    /// 확인 화면을 열어도 기록이 생기지 않는지 검사한다.
    ///
    /// - Parameter item: 선택한 실행이다.
    /// - Returns: 기기 알림을 대신하는 검증용 입력 상태다.
    func review(_ item: ActivityExecution) -> ActivityReviewViewModel {
      ActivityReviewViewModel(
        execution: item,
        store: store,
        cancelReminder: { id in
          precondition(store.activeExecution() == nil)
          cancelled.append(id)
        },
        didFinish: { finished.append($0) }
      )
    }

    /// 첫 실행과 보관할 입력이다.
    let first = self.execution()
    try store.replace(first, replacing: nil)
    /// 사용자가 처음 연 입력 화면이다.
    let model = review(first)
    /// 직접 완료한 시각을 고정한다.
    let now = first.schedule.endAt
    do {
      try await model.complete(minutes: "20", cost: "", at: now)
      preconditionFailure("평가 누락")
    } catch ActivityReviewViewModel.Issue.rating {}
    model.rating = .good
    for minutes in ["", "0", "181", "1.5", "-2"] {
      do {
        try await model.complete(minutes: minutes, cost: "0", at: now)
        preconditionFailure("시간 범위")
      } catch ActivityReviewViewModel.Issue.minutes {}
    }
    for cost in ["-1", "1.2", "무료", String(repeating: "9", count: 30)] {
      do {
        try await model.complete(minutes: "1", cost: cost, at: now)
        preconditionFailure("지출 범위")
      } catch ActivityReviewViewModel.Issue.cost {}
    }
    try FileManager.default.moveItem(at: folder, to: backup)
    do {
      try await model.complete(minutes: "1", cost: "0", at: now)
      preconditionFailure("저장 실패")
    } catch is CocoaError {}
    precondition(store.activeExecution() == first && store.records().isEmpty)
    precondition(cancelled.isEmpty && finished.isEmpty)
    try FileManager.default.moveItem(at: backup, to: folder)
    try await model.complete(minutes: "1", cost: "0", at: now)
    do {
      try await model.complete(minutes: "1", cost: "0", at: now)
      preconditionFailure("중복 저장")
    } catch ActivityReviewViewModel.Issue.changed {}

    /// 미입력은 무료 횟수나 지출 입력 횟수에 포함하지 않는다.
    let second = self.execution()
    try store.replace(second, replacing: nil)
    /// 실제 지출이 없는 두 번째 입력 화면이다.
    let next = review(second)
    next.rating = .normal
    try await next.complete(minutes: "180", cost: " ", at: now.addingTimeInterval(1))
    /// 이미 교체된 실행에 대한 요청을 거절한다.
    let old = self.execution()
    try store.replace(old, replacing: nil)
    /// 새로운 실행은 취소만 하고 완료 횟수에 포함하지 않는다.
    let current = self.execution()
    try store.replace(current, replacing: old.executionID)
    do {
      try await review(old).cancel()
      preconditionFailure("이전 실행 취소")
    } catch ActivityReviewViewModel.Issue.changed {}
    precondition(store.activeExecution() == current)
    try await review(current).cancel()
    /// 저장 이후 다시 읽은 기록이다.
    let restored = try FileActivityStore(fileURL: url)
    /// 실제 완료 두 건의 월간 요약이다.
    let summary = restored.monthlySummary(containing: now)
    precondition(summary.completedCount == 2 && summary.totalMinutes == 181)
    precondition(summary.freeCount == 1 && summary.expenseCount == 1)
    precondition(restored.records().map { $0.completion.rating } == [.normal, .good])
    precondition(restored.activeExecution() == nil)
    precondition(cancelled == [first.executionID, second.executionID, current.executionID])
    precondition(finished == cancelled)
    print("활동 평가·입력 범위·저장 실패 복구·중복 방지·알림 해제 검사 통과")
  }
}
