import Foundation

/// 활동 저장소와 지도에서 공유하는 기기 알림 서비스다.
///
/// 저장 성공 후에만 변경을 요청한다. 안내 종료만으로 예약을 취소하지 않는다.
nonisolated protocol ActivityNotificationService: Sendable {
  /// 저장된 실행의 예약을 등록하거나 같은 실행의 이전 예약을 교체한다.
  ///
  /// - Parameters:
  ///   - reminder: 사용자가 확정한 일정과 알림 선택이다.
  ///   - executionID: 현재 저장된 실행 ID다.
  /// - Returns: 권한 거부, 시간 경과, 등록 실패 등을 구분한 처리 결과다.
  func schedule(_ reminder: ActivityReminder, executionID: UUID) async -> ReminderStatus

  /// 교체, 완료 또는 취소가 저장된 활동의 예약을 제거한다.
  ///
  /// - Parameter executionID: 더 이상 알림이 필요하지 않은 실행 ID다.
  func cancel(executionID: UUID) async

  /// 앱 복원 시 진행 기록과 대조할 활동 예약을 확인한다.
  ///
  /// - Returns: 기기에 남은 활동 알림의 예약 ID 집합이다.
  func pendingIdentifiers() async -> Set<String>
}
