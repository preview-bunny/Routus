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
    print("동일 장소 방문별 평가 수정·복원 및 월간 집계 유지 검사 통과")
  }
}
