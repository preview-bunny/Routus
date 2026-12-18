import Foundation

/// 진행 중인 실행 한 건과 직접 완료한 기록을 관리한다.
@MainActor
protocol ActivityStore {
  /// 진행 중인 활동을 읽는다.
  ///
  /// - Returns: 현재 실행이며 진행 중인 활동이 없으면 nil이다.
  /// - Throws: 기기에서 기록을 읽지 못하면 발생한다.
  func activeExecution() throws -> ActivityExecution?

  /// 교체에 동의한 기존 실행과 현재 실행이 같을 때 새 활동을 저장한다.
  ///
  /// - Parameters:
  ///   - execution: 새로 결정한 활동이다.
  ///   - previousID: 교체할 실행 ID이며 최초 저장은 nil이다.
  /// - Throws: 실행이 달라졌거나 기록을 저장하지 못하면 발생한다.
  func replace(_ execution: ActivityExecution, replacing previousID: UUID?) throws

  /// 현재 실행의 일정이나 알림 설정을 변경한다.
  ///
  /// - Parameter execution: 사용자가 변경을 승인한 실행이다.
  /// - Throws: 현재 실행과 다르거나 변경을 저장하지 못하면 발생한다.
  func update(_ execution: ActivityExecution) throws

  /// 완료를 기록하고 진행 상태를 함께 해제한다.
  ///
  /// - Parameter completion: 실제 시간과 비용을 포함한 완료 입력이다.
  /// - Throws: 진행 중인 실행이 아니거나 저장하지 못하면 발생한다.
  func complete(_ completion: ActivityCompletion) throws

  /// 완료 기록을 남기지 않고 활동을 취소한다.
  ///
  /// - Parameter executionID: 취소에 동의한 실행 ID다.
  /// - Throws: 실행이 달라졌거나 취소를 저장하지 못하면 발생한다.
  func cancel(executionID: UUID) throws

  /// 서울 기준 월간 활동 요약을 계산한다.
  ///
  /// - Parameter date: 조회할 월에 속하는 시각이다.
  /// - Returns: 해당 월의 완료 기록을 집계한 값이다.
  /// - Throws: 기록을 읽지 못하면 발생한다.
  func monthlySummary(containing date: Date) throws -> MonthlySummary
}

/// 완료한 활동을 표시하는 데 필요한 정보만 보존한다.
nonisolated struct ActivityRecord: Codable, Equatable, Sendable {
  /// 처음 방문한 달을 구분할 장소 식별자다.
  let placeID: String
  /// 완료 당시의 장소명이다.
  let placeName: String
  /// 저장한 활동의 고유 식별자다.
  let activityID: String
  /// 완료 당시의 활동명이다.
  let activityName: String
  /// 서버가 전달한 활동 유형 코드다.
  let activityType: String
  /// 실제 활동 시간과 지출 및 평가다.
  var completion: ActivityCompletion
}
