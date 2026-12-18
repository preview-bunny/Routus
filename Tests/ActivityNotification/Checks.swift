import Foundation
import UserNotifications

/// 사용자 권한 창을 띄우거나 시스템에 알림을 등록하지 않는 테스트 센터다.
@MainActor
private final class TestCenter {
  /// 알림 등록 실패를 재현한다.
  struct Failure: Error {}

  /// 권한 요청 중 시간이 흐르는 상황을 재현할 시계다.
  var now = ISO8601DateFormatter().date(from: "2026-12-22T14:05:00+09:00")!
  /// 권한 응답까지의 지연 시간(초)이다.
  var delay: TimeInterval = 0
  /// 권한 확인 횟수다.
  var checks = 0
  /// 알림을 허용할지 결정한다.
  var allowed = true
  /// 등록 요청을 실패시킬지 결정한다.
  var fails = false
  /// 등록 중에 취소가 들어오는 상황을 재현한다.
  var pause = false
  /// 보류한 등록을 재개할 지점이다.
  var resume: CheckedContinuation<Void, Never>?

  /// 기기처럼 ID별로 한 요청만 보관한다.
  var requests: [String: UNNotificationRequest] = [:]
}

/// 권한, 예약, 조회, 취소를 메모리에서 처리한다.
extension TestCenter: ActivityNotificationCenter {
  /// 권한 응답을 기다린 뒤의 시간을 적용한다.
  ///
  /// - Returns: 테스트가 설정한 권한 상태다.
  func authorize() async -> Bool {
    self.checks += 1
    self.now.addTimeInterval(self.delay)
    return self.allowed
  }

  /// 알림 등록 지연과 실패를 재현한다.
  ///
  /// - Parameter request: 서비스가 생성한 실제 기기용 요청이다.
  /// - Throws: 테스트가 등록 실패를 지정한 경우 오류를 발생시킨다.
  func add(_ request: UNNotificationRequest) async throws {
    if self.fails { throw Failure() }
    if self.pause {
      await withCheckedContinuation { self.resume = $0 }
    }
    self.requests[request.identifier] = request
  }

  /// 지정한 예약을 제거한다.
  ///
  /// - Parameter identifier: 취소 대상 예약 ID다.
  func remove(_ identifier: String) {
    self.requests[identifier] = nil
  }

  /// 다른 기능에서 등록한 알림도 포함한다.
  ///
  /// - Returns: 테스트 중 대기하는 모든 예약의 ID다.
  func pending() async -> [String] {
    Array(self.requests.keys) + ["unrelated"]
  }
}

/// 알림 서비스의 공통 계약을 고정한 서울 시각으로 검증한다.
@main
private enum Checks {
  /// 종료 예정 시각인 오후 2시 40분이다.
  static let end = ISO8601DateFormatter().date(from: "2026-12-22T14:40:00+09:00")!
  /// 테스트할 활동 실행 ID다.
  static let id = UUID()

  /// 오후 2시 45분 마감으로 고정한 선택을 만든다.
  ///
  /// - Parameters:
  ///   - mode: 알림 선택이다.
  ///   - offset: 종료 예정 변경량(초)이다.
  ///   - custom: 사용자가 직접 선택한 시각이다.
  /// - Returns: 테스트할 알림이다.
  static func reminder(
    _ mode: ActivityReminder.Mode,
    offset: TimeInterval = 0,
    custom: Date? = nil
  ) -> ActivityReminder {
    ActivityReminder(
      executionID: self.id,
      mode: mode,
      endAt: self.end.addingTimeInterval(offset),
      deadline: self.end.addingTimeInterval(300),
      customFireAt: custom
    )
  }

  /// 종료 기준과 마감 기준, 절대 시각의 차이를 검증한다.
  static func checkModes() {
    precondition(self.reminder(.tenBefore).fireAt == self.end.addingTimeInterval(-600))
    /// 종료 예정 시각을 2분 늦추면 5분 전 알림도 함께 늦춰진다.
    let fiveBefore = self.reminder(.fiveBefore, offset: 120)
    precondition(fiveBefore.fireAt == self.end.addingTimeInterval(-180))
    precondition(self.reminder(.deadlineFiveBefore, offset: 120).fireAt == self.end)
    precondition(self.reminder(.custom, offset: 120, custom: self.end).fireAt == self.end)
    precondition(self.reminder(.off).fireAt == nil)
  }

  /// 대기 중인 실제 요청의 실행 ID, 트리거와 문구를 비교한다.
  static func checkRequests() async {
    /// 권한이 허용된 센터다.
    let center = TestCenter()
    /// 사용자에게 알림을 보내지 않는 테스트 서비스다.
    let service = LocalActivityNotificationService(center: center, now: { center.now })
    /// 변경 전후의 종료 예정, 직전, 마감 정각 예약이다.
    let reminders = [
      self.reminder(.end),
      self.reminder(.end, offset: 120),
      self.reminder(.fiveBefore),
      self.reminder(.custom, custom: self.end.addingTimeInterval(300))
    ]
    /// 종료 전, 정각, 이후 본문을 구분한다.
    var messages = Set<String>()
    for reminder in reminders {
      /// 같은 실행에 새 예약을 저장한 결과다.
      let status = await service.schedule(reminder, executionID: self.id)
      precondition(status == .scheduled && center.requests.count == 1)
      /// 다른 종류의 알림을 제외한 예약 목록이다.
      let pending = await service.pendingIdentifiers()
      precondition(pending == ["routus.activity." + self.id.uuidString])
      guard let request = center.requests[reminder.identifier],
            let trigger = request.trigger as? UNCalendarNotificationTrigger else {
        preconditionFailure("활동 예약 누락")
      }
      precondition(!trigger.repeats && trigger.dateComponents.date == reminder.fireAt)
      precondition(request.content.userInfo["executionID"] as? String == self.id.uuidString)
      messages.insert(request.content.body)
    }
    precondition(messages.count == 3)
    /// 알림 해제로 같은 실행의 예약만 제거한다.
    let off = await service.schedule(self.reminder(.off), executionID: self.id)
    precondition(off == .off && center.requests.isEmpty && center.checks == reminders.count)
  }

  /// 잘못된 시각, 권한 거부, 예약 실패와 재시도를 구분한다.
  static func checkFailures() async {
    /// 응답 조건을 바꾸는 센터다.
    let center = TestCenter()
    /// 권한 확인 전후에 같은 시계를 보는 서비스다.
    let service = LocalActivityNotificationService(center: center, now: { center.now })
    /// 마감을 1초 넘긴 시각이다.
    let tooLate = self.end.addingTimeInterval(301)
    /// 저장된 실행과 다른 ID의 시도다.
    let mismatch = await service.schedule(self.reminder(.end), executionID: UUID())
    precondition(mismatch == .failed)
    for date in [nil, tooLate, center.now, center.now.addingTimeInterval(-1)] {
      /// 직접 입력한 예약의 검증 결과다.
      let status = await service.schedule(
        self.reminder(.custom, custom: date),
        executionID: self.id
      )
      precondition(status == (date == nil || date == tooLate ? .failed : .elapsed))
    }
    precondition(center.checks == 0)
    center.allowed = false
    /// 권한 거부는 등록 실패와 구분한다.
    let denied = await service.schedule(self.reminder(.end), executionID: self.id)
    precondition(denied == .denied)
    center.allowed = true
    center.fails = true
    /// 기기 오류는 재시도할 수 있다.
    let failed = await service.schedule(self.reminder(.end), executionID: self.id)
    precondition(failed == .failed)
    center.fails = false
    /// 재시도한 예약의 결과다.
    let retry = await service.schedule(self.reminder(.end), executionID: self.id)
    precondition(retry == .scheduled)
    center.delay = 2_100
    /// 권한을 기다리다 예약 시각을 맞은 경우다.
    let elapsed = await service.schedule(self.reminder(.end), executionID: self.id)
    precondition(elapsed == .elapsed && center.requests.isEmpty)
  }

  /// 늦은 등록 응답이 완료 후 취소한 알림을 되살리지 않는지 확인한다.
  static func checkCancellation() async {
    /// 등록 완료를 보류하는 센터다.
    let center = TestCenter()
    center.pause = true
    /// 등록과 취소 순서를 보장할 서비스다.
    let service = LocalActivityNotificationService(center: center, now: { center.now })
    /// 취소보다 먼저 접수한 예약이다.
    let registration = Task { await service.schedule(self.reminder(.end), executionID: self.id) }
    /// 등록 요청이 누락되어도 검사가 무한 대기하지 않게 한다.
    let limit = ContinuousClock.now + .seconds(3)
    while center.resume == nil {
      precondition(.now < limit, "알림 등록 요청 대기 시간 초과")
      await Task.yield()
    }
    /// 등록 작업이 끝나기 전에 전달하는 취소 요청이다.
    let cancellation = Task { await service.cancel(executionID: self.id) }
    await Task.yield()
    center.resume?.resume()
    _ = await registration.value
    await cancellation.value
    await service.cancel(executionID: self.id)
    precondition(center.requests.isEmpty)
  }

  /// 전체 검사를 실행한다.
  static func main() async {
    self.checkModes()
    await self.checkRequests()
    await self.checkFailures()
    await self.checkCancellation()
    print("활동 알림 통과 · 선택, 예약 교체, 시각 검증, 권한, 재시도, 취소")
  }
}
