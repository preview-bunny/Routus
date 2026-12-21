import Foundation
import UserNotifications

/// 기기 권한과 예약 동작을 테스트에서 대체할 수 있도록 분리한다.
@MainActor
protocol ActivityNotificationCenter: AnyObject, Sendable {
  /// 현재 권한을 확인하고 아직 결정되지 않았다면 사용자에게 요청한다.
  ///
  /// - Returns: 알림 등록이 허용되면 참이다.
  /// - Throws: 기기가 권한 요청을 처리하지 못하면 오류를 전달한다.
  func authorize() async throws -> Bool

  /// 동일한 ID의 대기 알림을 새 요청으로 교체한다.
  ///
  /// - Parameter request: 반복하지 않는 활동 알림이다.
  /// - Throws: 기기 등록에 실패하면 오류를 전달한다.
  func add(_ request: UNNotificationRequest) async throws

  /// 대기 중인 예약 한 건을 제거한다.
  ///
  /// - Parameter identifier: 기기 예약 ID다.
  func remove(_ identifier: String) async

  /// 기기의 대기 예약 목록을 가져온다.
  ///
  /// - Returns: 앱 전체의 예약 ID 목록이다.
  func pending() async -> [String]
}

/// iOS의 사용자 알림 센터를 통해 기기 예약을 관리한다.
@MainActor
private final class SystemActivityNotificationCenter {
  /// 현재 앱이 사용하는 기기 알림 센터다.
  private let center = UNUserNotificationCenter.current()
}

/// 권한이 이미 결정된 경우 시스템 요청을 반복하지 않는다.
extension SystemActivityNotificationCenter: ActivityNotificationCenter {
  /// 알림 표시와 소리 권한을 확인한다.
  ///
  /// - Returns: 임시 허용을 포함하여 예약 가능한지 나타낸다.
  /// - Throws: 권한 요청 자체가 실패한 경우 오류를 전달한다.
  func authorize() async throws -> Bool {
    switch await self.center.notificationSettings().authorizationStatus {
    case .notDetermined:
      return try await self.center.requestAuthorization(options: [.alert, .sound])
    case .authorized, .provisional, .ephemeral:
      return true
    case .denied:
      return false
    @unknown default:
      return false
    }
  }

  /// 활동 알림을 기기에 등록한다.
  ///
  /// - Parameter request: 실행별 고유 ID를 갖는 예약이다.
  /// - Throws: 알림 센터에서 요청을 거절하면 오류를 전달한다.
  func add(_ request: UNNotificationRequest) async throws {
    try await self.center.add(request)
  }

  /// 기기 응답이 지연돼도 화면 전환을 막지 않도록 별도 큐에서 예약을 해제한다.
  ///
  /// 서비스는 삭제 호출이 반환될 때까지 다음 변경을 기다려 같은 실행의 예약 순서를 지킨다.
  ///
  /// - Parameter identifier: 취소할 예약 ID다.
  func remove(_ identifier: String) async {
    await withCheckedContinuation { continuation in
      DispatchQueue.global(qos: .utility).async {
        /// 시스템 연결이 응답을 기다릴 수 있어 알림 센터도 이 큐에서 가져온다.
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: [identifier])

        continuation.resume()
      }
    }
  }

  /// 현재 대기 중인 알림 요청에서 ID를 추출한다.
  ///
  /// - Returns: 아직 전달되지 않은 예약 ID 목록이다.
  func pending() async -> [String] {
    await self.center.pendingNotificationRequests().map(\.identifier)
  }
}

/// 잠금 화면에서 장소를 공개하지 않고 종료 시각과 다음 행동을 안내한다.
private enum ActivityAlert {
  /// 초 단위로 예약된 시각과 종료 예정 시각을 비교한다.
  ///
  /// - Parameters:
  ///   - endAt: 활동 종료 예정 시각이다.
  ///   - fireAt: 알림을 전달할 시각이다.
  /// - Returns: 실행 식별자를 넣기 전의 알림 내용이다.
  static func content(endAt: Date, fireAt: Date) -> UNMutableNotificationContent {
    /// 진행 카드와 같은 서울 시각을 표시한다.
    let clock = DateFormatter()
    clock.locale = Locale(identifier: "ko_KR")
    clock.timeZone = TimeZone(identifier: "Asia/Seoul")
    clock.dateFormat = "HH:mm"
    /// 잠금 화면에 표시할 종료 시각이다.
    let time = clock.string(from: endAt)
    /// 알림 트리거가 생략하는 소수점 이하 초를 제외한다.
    let remaining = Int(floor(endAt.timeIntervalSince1970) - floor(fireAt.timeIntervalSince1970))
    /// 제목은 남은 시간, 본문은 정확한 시각과 행동에 집중한다.
    let content = UNMutableNotificationContent()
    content.sound = .default
    if remaining > 0 {
      if remaining < 60 {
        content.title = "곧 활동이 끝나요"
      } else if remaining.isMultiple(of: 60) {
        content.title = "활동 종료 \(remaining / 60)분 전"
      } else {
        content.title = "활동 종료 약 \((remaining + 30) / 60)분 전"
      }
      content.body = "\(time) 종료 예정이에요. 마무리를 준비해 주세요."
    } else {
      content.title = remaining == 0 ? "활동 종료 시간이에요" : "활동 종료 예정 시간이 지났어요"
      content.body = "종료 예정 \(time) · 활동을 마쳤다면 완료를 기록해 주세요."
    }
    return content
  }
}

/// 활동별로 한 번만 울리는 로컬 알림을 관리한다.
///
/// 앱에서 한 인스턴스를 공유해 권한 요청이나 등록 중 들어온 수정과 취소를 순서대로 처리한다.
@MainActor
final class LocalActivityNotificationService {
  /// 권한 조회와 등록을 담당하는 기기 또는 테스트용 센터다.
  private let center: any ActivityNotificationCenter
  /// 권한 대기 중에도 현재 시각을 다시 확인하기 위한 시계다.
  private let now: () -> Date

  /// 예약을 변경하는 작업이 비동기 응답을 기다리고 있는지 나타낸다.
  private var isBusy = false
  /// 먼저 요청된 변경부터 처리하기 위한 대기열이다.
  private var waiters: [CheckedContinuation<Void, Never>] = []

  /// 기기의 알림 센터와 현재 시각을 사용한다.
  convenience init() {
    self.init(center: SystemActivityNotificationCenter(), now: Date.init)
  }

  /// 검증할 센터와 시계를 주입한다.
  ///
  /// - Parameters:
  ///   - center: 기기 알림 등록과 취소를 처리할 센터다.
  ///   - now: 호출 시점의 현재 시각을 반환한다.
  init(center: any ActivityNotificationCenter, now: @escaping () -> Date) {
    self.center = center
    self.now = now
  }

  /// 이전 변경 작업이 끝나기 전에는 다음 예약을 시작하지 않는다.
  private func acquire() async {
    if self.isBusy {
      await withCheckedContinuation { self.waiters.append($0) }
    } else {
      self.isBusy = true
    }
  }

  /// 대기 중인 다음 작업에 변경 순서를 넘긴다.
  private func release() {
    if self.waiters.isEmpty {
      self.isBusy = false
    } else {
      self.waiters.removeFirst().resume()
    }
  }

  /// 절대 시각을 시간대 변경에도 유지되는 일회성 달력 알림으로 변환한다.
  ///
  /// - Parameters:
  ///   - reminder: 실행 ID와 종료 예정 시각을 담은 선택이다.
  ///   - fireAt: 현재 이후이며 마감 이내인 예약 시각이다.
  /// - Returns: 알림 진입 시 실행을 식별할 수 있는 단일 요청이다.
  private func request(for reminder: ActivityReminder, at fireAt: Date) -> UNNotificationRequest {
    /// 날짜가 자정을 넘더라도 연도부터 초까지 고정한다.
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = .gmt

    /// 기기 현지 시간대가 바뀌어도 같은 순간에 울리도록 시간대를 포함한다.
    let components = calendar.dateComponents(
      [.calendar, .timeZone, .year, .month, .day, .hour, .minute, .second],
      from: fireAt
    )

    /// 반복 없이 사용자가 선택한 시각에만 울리는 조건이다.
    let trigger = UNCalendarNotificationTrigger(dateMatching: components, repeats: false)
    /// 잠금 화면에 장소와 좌표를 노출하지 않는 알림 내용이다.
    let content = ActivityAlert.content(endAt: reminder.endAt, fireAt: fireAt)
    content.userInfo = [ActivityReminder.executionIDKey: reminder.executionID.uuidString]
    return UNNotificationRequest(
      identifier: reminder.identifier,
      content: content,
      trigger: trigger
    )
  }
}

/// 저장된 활동에 한해 예약 변경과 복원용 조회를 제공한다.
///
/// 호출자와 관계없이 예약 대기열과 알림 센터를 메인 액터에서 함께 관리한다.
extension LocalActivityNotificationService: ActivityNotificationService {
  /// 허용된 알림을 등록하고 오래된 요청이 새 실행을 덮어쓰지 않도록 ID를 확인한다.
  ///
  /// - Parameters:
  ///   - reminder: 저장된 알림 선택이다.
  ///   - executionID: 저장소에서 확인한 현재 실행 ID다.
  /// - Returns: 이 예약 시도에 대한 상태다.
  @MainActor
  func schedule(_ reminder: ActivityReminder, executionID: UUID) async -> ReminderStatus {
    guard
      executionID == reminder.executionID
    else {
      return .failed
    }

    await self.acquire()

    defer { self.release() }

    if let status = reminder.blockingStatus(at: self.now()) {
      if status != .failed {
        await self.center.remove(reminder.identifier)
      }
      return status
    }

    guard
      let fireAt = reminder.fireAt
    else {
      return .failed
    }

    do {
      guard
        try await self.center.authorize()
      else {
        await self.center.remove(reminder.identifier)

        return .denied
      }

      if let status = reminder.blockingStatus(at: self.now()) {
        await self.center.remove(reminder.identifier)

        return status
      }

      try await self.center.add(self.request(for: reminder, at: fireAt))

      return .scheduled
    } catch {
      await self.center.remove(reminder.identifier)

      return .failed
    }
  }

  /// 활동 완료나 취소가 저장된 뒤 남은 예약을 해제한다.
  ///
  /// - Parameter executionID: 해제할 활동의 실행 ID다.
  @MainActor
  func cancel(executionID: UUID) async {
    await self.acquire()

    defer { self.release() }

    await self.center.remove(ActivityReminder.identifier(for: executionID))
  }

  /// 앞선 예약 변경을 기다린 뒤 복원에 필요한 활동 알림만 조회한다.
  ///
  /// 기기의 목록 응답이 늦어도 이후 활동 완료와 취소를 막지 않도록 조회 전에
  /// 변경 순서를 넘긴다. 복원 화면은 응답 시점에 진행 중인 활동을 다시 확인한다.
  ///
  /// - Returns: 현재 대기 중인 활동 예약 ID 집합이다.
  @MainActor
  func pendingIdentifiers() async -> Set<String> {
    await self.acquire()

    self.release()

    return Set(await self.center.pending().filter { $0.hasPrefix(ActivityReminder.prefix) })
  }
}

#if DEBUG
/// 개발 빌드에서만 실제 예약의 원문을 확인한다.
@MainActor
protocol DebugReminderCenter: ActivityNotificationCenter {
  /// 기기에서 아직 전달하지 않은 알림을 읽는다.
  ///
  /// - Returns: 현재 대기 중인 요청 전체다.
  func pendingRequests() async -> [UNNotificationRequest]
}

/// 이미 예약한 문구를 그대로 사용하기 위해 iOS의 요청을 읽는다.
extension SystemActivityNotificationCenter: DebugReminderCenter {
  /// 기기 대기열에 남아 있는 원본 요청을 조회한다.
  ///
  /// - Returns: 활동 및 개발용 알림 요청이다.
  func pendingRequests() async -> [UNNotificationRequest] {
    await self.center.pendingNotificationRequests()
  }
}

/// 진행 활동의 실제 알림을 별도 식별자로 복사해 전달한다.
@MainActor
struct DebugReminder {
  /// 테스트를 다시 예약하면 이전 테스트 한 건만 교체한다.
  static let identifier = "routus.debug.reminder"
  /// 실제 앱과 같은 권한 처리 및 알림 등록 경로를 사용한다.
  private let center: any DebugReminderCenter

  /// 기기 센터 또는 검증용 대역을 연결한다.
  ///
  /// - Parameter center: 지정하지 않으면 iOS 알림 센터를 사용한다.
  init(center: (any DebugReminderCenter)? = nil) {
    self.center = center ?? SystemActivityNotificationCenter()
  }

  /// 메뉴에서 확인한 현재 활동 원본과 기존 테스트 예약을 구분한다.
  struct Preview {
    /// 복사할 수 있는 현재 활동의 원본 알림이다.
    let original: UNNotificationRequest?
    /// 다른 실행의 예약과 구별되는 개발용 알림이다.
    let test: UNNotificationRequest?

    /// 실행 ID를 노출하지 않고 원본 문구와 예약 시각을 보여 준다.
    var message: String {
      /// 권한이나 예약 조회가 지연될 때는 이 문구를 사용하지 않는다.
      var rows: [String] = []

      if let original {
        /// 기기에 등록된 달력 알림의 다음 전달 시각이다.
        let date = (original.trigger as? UNCalendarNotificationTrigger)?.nextTriggerDate()
        rows.append("활동 · " + Self.time(date))
        rows.append(original.content.title)
        rows.append(original.content.body)
      }

      if let test {
        /// 테스트 알림이 실제로 전달될 예정인 절대 시각이다.
        let timestamp = test.content.userInfo["debugFireAt"] as? Double
        rows.append("테스트 · " + Self.time(timestamp.map(Date.init(timeIntervalSince1970:))))
      }

      if rows.isEmpty {
        rows.append("대기 중인 예약 없음")
      }

      rows.append(self.original == nil
        ? "현재 활동의 종료 알림을 먼저 예약해 주세요."
        : "제목 앞에 (개발용)만 붙여요. 원래 예약은 유지돼요.")
      return rows.joined(separator: "\n")
    }

    /// 알림 전달 시각을 기기 시간대에서 초까지 표시한다.
    ///
    /// - Parameter date: 기기 예약에서 확인한 다음 전달 시각이다.
    /// - Returns: 전달 시각 또는 시각을 확인할 수 없다는 안내다.
    private static func time(_ date: Date?) -> String {
      return date?.formatted(date: .omitted, time: .standard) ?? "시각 확인 불가"
    }
  }

  /// 현재 실행과 개발용 식별자에 해당하는 예약만 확인한다.
  ///
  /// - Parameter executionID: 현재 진행 중인 활동이 없으면 nil이다.
  /// - Returns: 실제로 등록된 원본과 테스트 예약이다.
  func preview(executionID: UUID?) async -> Preview {
    /// 다른 실행이나 다른 기능의 알림은 표시하거나 복사하지 않는다.
    let identifier = executionID.map(ActivityReminder.identifier(for:))

    /// 한 번의 응답에서 원본과 사본을 함께 찾는다.
    let requests = await self.center.pendingRequests()

    return Preview(
      original: requests.first { $0.identifier == identifier },
      test: requests.first { $0.identifier == Self.identifier }
    )
  }

  /// 현재 활동의 대기 예약을 복사하고 표시 문구는 제목 앞에만 표식을 붙인다.
  ///
  /// - Parameters:
  ///   - seconds: 10초 또는 30초의 대기 시간이다.
  ///   - executionID: 메뉴에서 확인한 활동의 실행 ID다.
  ///   - isCurrent: 기기 응답을 기다리는 동안 활동이 교체되었는지 확인한다.
  /// - Returns: 원본이 없으면 꺼짐, 그 외에는 테스트 예약 처리 결과다.
  func schedule(
    seconds: Int,
    executionID: UUID?,
    isCurrent: (UUID) -> Bool = { _ in true }
  ) async -> ReminderStatus {
    guard
      seconds == 10 || seconds == 30
    else {
      return .failed
    }
    guard
      let executionID,
      isCurrent(executionID)
    else {
      return .off
    }

    do {
      guard
        try await self.center.authorize()
      else {
        return .denied
      }

      /// 메뉴를 연 뒤 예약이 바뀌거나 이미 전달됐을 수 있어 다시 확인한다.
      let preview = await self.preview(executionID: executionID)

      guard
        let original = preview.original,
        isCurrent(executionID)
      else {
        return .off
      }
      guard
        let content = original.content.mutableCopy() as? UNMutableNotificationContent
      else {
        return .failed
      }

      content.title = "(개발용) " + original.content.title
      // 테스트를 눌러도 실제 활동의 완료 화면을 열지 않도록 전달 정보만 분리한다.
      content.userInfo = ["debugFireAt": Date().timeIntervalSince1970 + Double(seconds)]

      /// 반복 없이 한 번만 전달하는 요청이다.
      let trigger = UNTimeIntervalNotificationTrigger(
        timeInterval: TimeInterval(seconds),
        repeats: false
      )

      /// 같은 식별자로 기존 테스트만 교체한다.
      let request = UNNotificationRequest(
        identifier: Self.identifier,
        content: content,
        trigger: trigger
      )

      try await self.center.add(request)

      return .scheduled
    } catch {
      return .failed
    }
  }

  /// 실제 활동의 예약 및 전달된 알림을 유지하고 테스트 대기 건만 제거한다.
  func cancel() async {
    await self.center.remove(Self.identifier)
  }

  /// 권한을 요청하지 않고 기기의 현재 표시 권한을 조회한다.
  ///
  /// - Returns: 권한과 배너 설정을 구분한 설명이다.
  static func permissionText() async -> String {
    /// 배너 비활성화와 알림 권한 거부를 구분한다.
    let settings = await UNUserNotificationCenter.current().notificationSettings()

    /// 설정 화면에 표시할 권한 상태다.
    let permission: String
    switch settings.authorizationStatus {
    case .notDetermined: permission = "미결정 · 예약 시 요청"
    case .denied: permission = "거부됨"
    case .provisional: permission = "조용히 전달"
    case .ephemeral: permission = "임시 허용"
    case .authorized: permission = settings.alertSetting == .enabled ? "허용" : "허용 · 알림 표시 꺼짐"
    @unknown default: permission = "확인 불가"
    }
    return "알림 권한 · " + permission
  }
}
#endif
