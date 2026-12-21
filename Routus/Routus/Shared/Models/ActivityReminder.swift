import Foundation

/// 한 번 결정한 활동에 대한 기기 알림 선택과 일정이다.
nonisolated struct ActivityReminder: Equatable, Sendable {
  /// 종료 또는 마감을 기준으로 예약하거나 사용자가 직접 시각을 선택한다.
  enum Mode: String, Sendable {
    /// 활동 종료 예정 시각에 알린다.
    case end
    /// 활동 종료 10분 전에 알린다.
    case tenBefore
    /// 활동 종료 5분 전에 알린다.
    case fiveBefore
    /// 자투리 시간 마감 5분 전에 알린다.
    case deadlineFiveBefore
    /// 사용자가 지정한 절대 시각에 알린다.
    case custom
    /// 활동만 유지하고 알림을 끈다.
    case off
  }

  /// 다른 기기 알림과 구분하는 활동 예약 식별자의 접두어다.
  static let prefix = "routus.activity."
  /// 알림을 탭했을 때 앱에서 실행 ID를 읽을 키다.
  static let executionIDKey = "executionID"

  /// 같은 활동을 다시 선택해도 구분할 수 있는 실행 ID다.
  let executionID: UUID
  /// 사용자가 고른 알림 기준이다.
  let mode: Mode
  /// 승인된 활동 종료 예정 시각이다.
  let endAt: Date
  /// 검색 시 고정한 자투리 시간의 마감이다.
  let deadline: Date
  /// 기기에 예약할 초 단위 시각이며 알림을 끄면 nil이다.
  let fireAt: Date?

  /// 같은 실행의 알림을 편집할 때 재사용하는 예약 ID다.
  var identifier: String {
    Self.identifier(for: self.executionID)
  }

  /// 저장 전에도 권한 요청 없이 선택한 알림 시각을 계산한다.
  ///
  /// - Parameters:
  ///   - executionID: 활동 결정마다 부여한 실행 ID다.
  ///   - mode: 선택한 알림 기준이며 기본값은 종료 시점이다.
  ///   - endAt: 도보와 현장 활동을 반영한 종료 예정 시각이다.
  ///   - deadline: 사용자가 정한 자투리 시간의 마감이다.
  ///   - customFireAt: 직접 지정 모드에서 사용할 절대 시각이다.
  init(
    executionID: UUID,
    mode: Mode = .end,
    endAt: Date,
    deadline: Date,
    customFireAt: Date? = nil
  ) {
    self.executionID = executionID
    self.mode = mode
    self.endAt = endAt
    self.deadline = deadline

    /// 달력 알림은 초 단위이므로 실제 예약에 사용할 정밀도로 검증한다.
    let selected: Date?
    switch mode {
    case .end:
      selected = endAt
    case .tenBefore:
      selected = endAt.addingTimeInterval(-600)
    case .fiveBefore:
      selected = endAt.addingTimeInterval(-300)
    case .deadlineFiveBefore:
      selected = deadline.addingTimeInterval(-300)
    case .custom:
      selected = customFireAt
    case .off:
      selected = nil
    }
    self.fireAt = selected.map { date in
      Date(timeIntervalSince1970: date.timeIntervalSince1970.rounded(.down))
    }
  }

  /// 실행 ID에서 기기 예약 ID를 만든다.
  ///
  /// - Parameter executionID: 예약 또는 취소 대상의 실행 ID다.
  /// - Returns: 활동별로 고정된 예약 ID다.
  static func identifier(for executionID: UUID) -> String {
    Self.prefix + executionID.uuidString
  }

  /// 저장 직전과 권한 응답 후 같은 기준으로 예약 가능 여부를 확인한다.
  ///
  /// - Parameter now: 검증 시점의 현재 시각이다.
  /// - Returns: 예약을 진행할 수 있으면 nil, 중단해야 하면 해당 상태다.
  func blockingStatus(at now: Date) -> ReminderStatus? {
    if self.mode == .off {
      return .off
    }
    guard
      let fireAt = self.fireAt,
      fireAt <= self.deadline
    else {
      return .failed
    }

    return fireAt <= now ? .elapsed : nil
  }
}

/// 활동 저장 결과와 별도로 관리하는 알림 상태다.
nonisolated enum ReminderStatus: String, Sendable {
  /// 사용자가 알림을 껐다.
  case off
  /// 기기에서 알림 권한을 거부했다.
  case denied
  /// 기기에 한 번 울리는 알림을 등록했다.
  case scheduled
  /// 시각이 유효하지 않거나 알림 등록에 실패했다.
  case failed
  /// 예약 시각이 지났으며 알림 전달이나 활동 완료를 의미하지 않는다.
  case elapsed
}
