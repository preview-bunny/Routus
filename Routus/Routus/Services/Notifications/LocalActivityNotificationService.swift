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
  func remove(_ identifier: String)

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

  /// 실행 ID에 해당하는 알림만 해제한다.
  ///
  /// - Parameter identifier: 취소할 예약 ID다.
  func remove(_ identifier: String) {
    self.center.removePendingNotificationRequests(withIdentifiers: [identifier])
  }

  /// 현재 대기 중인 알림 요청에서 ID를 추출한다.
  ///
  /// - Returns: 아직 전달되지 않은 예약 ID 목록이다.
  func pending() async -> [String] {
    await self.center.pendingNotificationRequests().map(\.identifier)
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
    let content = UNMutableNotificationContent()
    content.title = "Routus 활동 알림"
    content.sound = .default
    content.userInfo = [ActivityReminder.executionIDKey: reminder.executionID.uuidString]
    if calendar.isDate(fireAt, equalTo: reminder.endAt, toGranularity: .second) {
      content.body = "활동 종료 예정 시각이에요. 활동을 마쳤는지 확인해 주세요."
    } else if fireAt < reminder.endAt {
      content.body = "활동 종료 전이에요. 남은 시간을 확인해 주세요."
    } else {
      content.body = "활동 종료 예정 시각이 지났어요. 활동을 마쳤는지 확인해 주세요."
    }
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
    guard executionID == reminder.executionID else { return .failed }
    await self.acquire()
    defer { self.release() }

    if let status = reminder.blockingStatus(at: self.now()) {
      if status != .failed { self.center.remove(reminder.identifier) }
      return status
    }
    guard let fireAt = reminder.fireAt else { return .failed }

    do {
      guard try await self.center.authorize() else {
        self.center.remove(reminder.identifier)
        return .denied
      }
      if let status = reminder.blockingStatus(at: self.now()) {
        self.center.remove(reminder.identifier)
        return status
      }
      try await self.center.add(self.request(for: reminder, at: fireAt))
      return .scheduled
    } catch {
      self.center.remove(reminder.identifier)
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
    self.center.remove(ActivityReminder.identifier(for: executionID))
  }

  /// 앞선 변경이 완료된 후 다른 종류의 알림을 제외한 예약을 조회한다.
  ///
  /// - Returns: 현재 대기 중인 활동 예약 ID 집합이다.
  @MainActor
  func pendingIdentifiers() async -> Set<String> {
    await self.acquire()
    defer { self.release() }
    return Set(await self.center.pending().filter { $0.hasPrefix(ActivityReminder.prefix) })
  }
}
