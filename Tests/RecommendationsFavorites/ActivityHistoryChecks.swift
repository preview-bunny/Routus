import Foundation

/// 동일 장소의 평가 변경과 월간 통계를 검증한다.
extension FavoritesChecks {
  /// 완료한 방문 한 건만 수정하고 재실행 후에도 집계가 유지되는지 확인한다.
  ///
  /// - Parameter directory: 테스트 전용 임시 폴더다.
  /// - Throws: 저장과 복원에 실패하면 전달한다.
  static func checkHistory(in directory: URL) throws {
    /// 다른 검사와 분리한 기록 경로다.
    let url = directory.appendingPathComponent("history.json")
    /// 이번 검사에서 공유할 저장소다.
    let store = try FileActivityStore(fileURL: url)
    /// 같은 장소의 첫 번째 방문이다.
    let first = self.execution()
    /// 첫 방문의 완료 시각이다.
    let date = first.schedule.endAt
    precondition(store.records().isEmpty)
    for item in [first, self.execution()] {
      /// 첫 방문은 무료이고 두 번째는 지출을 기록하지 않았다.
      let initial = item.executionID == first.executionID
      try store.replace(item, replacing: nil)
      try store.complete(ActivityCompletion(
        executionID: item.executionID,
        completedAt: date.addingTimeInterval(initial ? 0 : 3600),
        actualMinutes: 20,
        actualCostKRW: initial ? 0 : nil,
        rating: .normal
      )!)
    }
    /// 평가 수정 전의 월간 집계다.
    let model = ActivityHistoryViewModel(store: store, date: date)
    /// 평가를 바꿔도 유지해야 할 값이다.
    let before = model.summary
    precondition(before.completedCount == 2 && before.totalMinutes == 40)
    precondition(before.expenseCount == 1 && before.freeCount == 1)
    try store.updateRating(.good, executionID: first.executionID)
    try store.updateRating(.good, executionID: first.executionID)
    /// 재실행 후 최신 방문부터 복원한 기록이다.
    let saved = try FileActivityStore(fileURL: url)
    /// 평가를 바꾼 첫 번째 방문은 목록의 두 번째 행이다.
    let rows = saved.records()
    precondition(rows.count == 2 && saved.monthlySummary(containing: date) == before)
    precondition(rows[0].completion.rating == .normal && rows[1].completion.rating == .good)
    precondition(model.detail(for: rows[0].completion).contains("지출 미입력"))
    precondition(model.detail(for: rows[1].completion).contains("무료"))
    /// 같은 장소를 다음 달에도 방문해 첫 방문 집계의 이동을 검증한다.
    let later = self.execution()
    /// 서울 기준 다음 달에 속하는 시각이다.
    let nextMonth = before.monthStart.addingTimeInterval(32 * 86400)
    try store.replace(later, replacing: nil)
    try store.complete(ActivityCompletion(
      executionID: later.executionID,
      completedAt: nextMonth,
      actualMinutes: 10,
      actualCostKRW: 4500,
      rating: .good
    )!)
    /// 완료 기록을 삭제해도 유지해야 하는 진행 중 활동이다.
    let active = self.execution()
    try store.replace(active, replacing: nil)
    try store.setPreferencesEnabled(true)
    try store.deleteRecord(executionID: first.executionID)
    precondition(model.summary.completedCount == 1 && model.summary.totalMinutes == 20)
    precondition(model.summary.freeCount == 0 && model.summary.expenseCount == 0)
    precondition(store.records().last == rows[0])
    precondition(store.monthlySummary(containing: nextMonth).firstVisitCount == 0)

    do {
      try store.deleteRecord(executionID: first.executionID)
      preconditionFailure("이미 삭제한 기록을 다시 삭제함")
    } catch FileActivityStore.StoreError.staleExecution {}

    try store.deleteRecord(executionID: rows[0].completion.executionID)
    precondition(model.summary.completedCount == 0 && model.summary.countsByActivityType.isEmpty)
    /// 다시 연 저장소에서도 다음 달 방문과 기존 설정만 남아야 한다.
    let reopened = try FileActivityStore(fileURL: url)
    precondition(reopened.activeExecution() == active && reopened.usesPreferences)
    precondition(reopened.records().count == 1)
    precondition(reopened.monthlySummary(containing: nextMonth).firstVisitCount == 1)
    precondition(reopened.monthlySummary(containing: nextMonth).totalCostKRW == 4500)
    /// 파일 경로를 사용할 수 없게 만들어 쓰기 실패 시 메모리 상태를 검사한다.
    let blocked = directory.appendingPathComponent("blocked-history.json")
    try FileManager.default.copyItem(at: url, to: blocked)
    /// 저장 대상 파일을 같은 이름의 폴더로 교체할 임시 저장소다.
    let failing = try FileActivityStore(fileURL: blocked)
    try FileManager.default.removeItem(at: blocked)
    try FileManager.default.createDirectory(at: blocked, withIntermediateDirectories: false)

    do {
      try failing.deleteRecord(executionID: later.executionID)
      preconditionFailure("쓰기 실패가 전달되지 않음")
    } catch {
      precondition(failing.records() == reopened.records())
    }

    try reopened.deleteRecord(executionID: later.executionID)
    precondition(reopened.monthlySummary(containing: nextMonth).totalCostKRW == 0)
    print("방문별 삭제·월간 통계 재계산·복원·저장 실패 검사 통과")
    print("동일 장소 방문별 평가 수정·복원 및 월간 집계 유지 검사 통과")
  }
}
