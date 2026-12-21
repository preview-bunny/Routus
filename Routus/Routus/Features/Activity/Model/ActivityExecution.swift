import Foundation

/// 한 번 결정한 활동의 표시 정보와 검증된 일정 및 기기 알림 상태를 보관한다.
///
/// 시간 판정과 예약은 각각 담당 서비스에서 수행하고 저장소는 결과 값만 복원한다.
nonisolated struct ActivityExecution: Codable, Equatable, Sendable {
  /// 같은 활동을 다시 결정할 때도 새로 발급하는 실행 식별자다.
  let executionID: UUID
  /// 추천 장소의 고유 식별자다.
  let placeID: String
  /// 서버에서 받은 활동 식별자다.
  let activityID: String
  /// 기록과 진행 카드에 표시할 장소명이다.
  let placeName: String
  /// 사용자가 결정한 활동명이다.
  let activityName: String
  /// 취향과 통계에 사용할 활동 유형 코드다.
  let activityType: String
  /// 길찾기 도착 지점의 좌표다.
  let destination: Coordinate
  /// 예상 1인 필수 비용이며 단위는 원이고 미확인은 nil이다.
  let estimatedCostKRWPerPerson: Int?
  /// 최초 결정 버튼을 누른 시각이다.
  let decidedAt: Date
  /// 출발지 기준과 종료 시각을 다시 확인해야 하는지 나타낸다.
  var needsReconfirmation: Bool
  /// 마지막으로 승인한 출발 기준과 일정이다.
  var schedule: Schedule
  /// 해당 실행에서 마지막으로 요청한 종료 알림이다.
  var reminder: Reminder

  /// 시간 서비스가 검증한 일정의 저장용 값이다.
  struct Schedule: Codable, Equatable, Sendable {
    /// 경로를 확인한 출발 지점이다.
    let origin: Coordinate
    /// 수동 선택 지역을 기준으로 한 추정인지 나타낸다.
    let isEstimated: Bool
    /// 마지막으로 승인한 출발 시각이다.
    let departureAt: Date
    /// 편도 이동 시간이며 단위는 초다.
    let walkingSeconds: Int
    /// 현장 활동 시간이며 단위는 초다.
    let activitySeconds: Int
    /// 영업 시작 등으로 도착이 허용되는 최초 시각이다.
    let earliestArrivalAt: Date?
    /// 마지막으로 도착할 수 있는 시각이다.
    let latestArrivalAt: Date
    /// 사용자가 승인한 활동 종료 예정 시각이다.
    let endAt: Date
    /// 처음 입력한 자투리 시간의 마감 시각이다.
    let deadline: Date
  }

  /// 알림 서비스와 주고받은 값과 늦은 응답을 구분할 요청 번호를 보관한다.
  struct Reminder: Codable, Equatable, Sendable {
    /// 알림을 변경하거나 재시도할 때마다 발급하는 식별자다.
    let requestID: UUID
    /// 실행별 기기 알림 식별자다.
    let identifier: String
    /// 알림 선택의 공통 코드다.
    let mode: String
    /// 사용자가 선택한 알림 시각이며 끈 경우 nil이다.
    let fireAt: Date?
    /// 마지막 예약 결과 코드이며 응답 대기 중에는 nil이다.
    var status: String?
  }
}
