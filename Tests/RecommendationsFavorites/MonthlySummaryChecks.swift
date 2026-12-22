import Foundation

/// 공통 명세의 완료 입력과 서울 기준 월간 집계를 검사한다.
extension FavoritesChecks {
  /// 월 경계와 무료·미입력 및 첫 방문 처리 결과를 확인한다.
  static func checkMonthlySummary() {
    /// 2026년 12월 1일 서울 자정이다.
    let start = ISO8601DateFormatter().date(from: "2026-12-01T00:00:00+09:00")!
    /// 테스트에 필요한 시간과 비용으로 한 실행의 완료 입력을 만든다.
    ///
    /// - Parameters:
    ///   - minutes: 실제 현장 활동 시간이며 단위는 분이다.
    ///   - cost: 선택적으로 입력한 원 단위 지출이다.
    ///   - date: 완료한 시각이다.
    /// - Returns: 입력이 유효하면 완료 기록이며 범위를 벗어나면 nil이다.
    func completion(_ minutes: Int, _ cost: Int?, _ date: Date) -> ActivityCompletion? {
      ActivityCompletion(
        executionID: UUID(),
        completedAt: date,
        actualMinutes: minutes,
        actualCostKRW: cost,
        rating: .good
      )
    }

    precondition(completion(0, nil, start) == nil)
    precondition(completion(181, nil, start) == nil)
    precondition(completion(1, -1, start) == nil)
    precondition(completion(1, nil, start) != nil)
    precondition(completion(180, 0, start) != nil)
    /// 무료 세 건, 유료 세 건, 미입력 두 건이다.
    let costs: [Int?] = [0, 0, 0, 4500, 4500, 4500, nil, nil]

    /// 이전에 방문한 장소와 이달에 두 번 방문한 장소를 포함한 전체 기록이다.
    var history = costs
      .enumerated()
      .map { index, cost in
        (
          placeID: String(index / 2),
          activityType: "rest",
          completion: completion(20, cost, start)!
        )
      }

    history.append(("0", "walk", completion(10, nil, start.addingTimeInterval(-1))!))
    /// 다음 달 자정에 마친 활동은 이달에서 빠져야 한다.
    let next = ISO8601DateFormatter().date(from: "2027-01-01T00:00:00+09:00")!
    history.append(("4", "walk", completion(10, nil, next)!))
    /// 12월 집계는 입력 순서와 무관해야 한다.
    let result = MonthlySummary(containing: start, history: history.reversed())
    precondition(result.completedCount == 8 && result.totalMinutes == 160)
    precondition(result.averageMinutes == 20 && result.firstVisitCount == 3)
    precondition(result.expenseCount == 6 && result.totalCostKRW == 13500)
    precondition(result.freeCount == 3 && result.countsByActivityType == ["rest": 8])

    /// 지출을 기록하지 않은 월의 평균 반올림과 무료 횟수를 확인한다.
    let unpaid = MonthlySummary(
      containing: next,
      history: history + [
        ("4", "walk", completion(11, nil, next)!)
      ]
    )

    precondition(unpaid.expenseCount == 0 && unpaid.freeCount == 0 && unpaid.averageMinutes == 11)
    precondition(MonthlySummary(containing: start, history: []).completedCount == 0)
    print("완료 입력·월 경계·첫 방문·평균·무료와 미입력 검사 통과")
  }
}
