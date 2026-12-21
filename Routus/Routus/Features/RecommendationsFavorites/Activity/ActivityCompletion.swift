import Foundation

/// 사용자가 직접 완료한 한 번의 활동과 평가를 기록한다.
nonisolated struct ActivityCompletion: Codable, Equatable, Sendable {
  /// 완료할 때 선택하거나 기록에서 수정하는 평가다.
  enum Rating: String, Codable, Sendable {
    /// 취향 계산에 가점을 주는 평가다.
    case good
    /// 평가 가점이 없는 기본 반응이다.
    case normal
  }

  /// 같은 활동을 다시 방문해도 매번 달라지는 실행 식별자다.
  let executionID: UUID
  /// 서울 기준 집계 월을 결정하는 실제 완료 시각이다.
  let completedAt: Date
  /// 도보를 제외한 실제 현장 활동 시간이며 단위는 분이다.
  let actualMinutes: Int
  /// 입력한 실제 지출액이며 단위는 원이고 미입력은 nil이다.
  let actualCostKRW: Int?
  /// 이번 실행에서 사용자가 선택한 평가다.
  var rating: Rating

  /// 현장 시간과 지출이 허용 범위 안에 있을 때만 완료 기록을 만든다.
  ///
  /// - Parameters:
  ///   - executionID: 진행 중인 실행의 고유 식별자다.
  ///   - completedAt: 사용자가 직접 활동을 마친 시각이다.
  ///   - actualMinutes: 1~180분 사이의 실제 활동 시간이다.
  ///   - actualCostKRW: 0원 이상의 실제 지출이며 미입력은 nil이다.
  ///   - rating: 완료 화면에서 고른 평가다.
  init?(
    executionID: UUID,
    completedAt: Date,
    actualMinutes: Int,
    actualCostKRW: Int?,
    rating: Rating
  ) {
    guard
      (1...180).contains(actualMinutes),
      (actualCostKRW ?? 0) >= 0
    else {
      return nil
    }

    self.executionID = executionID
    self.completedAt = completedAt
    self.actualMinutes = actualMinutes
    self.actualCostKRW = actualCostKRW
    self.rating = rating
  }
}
