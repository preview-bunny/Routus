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

  /// 복원용 예약 조회를 의도적으로 보류할지 결정한다.
  var pauseLookup = false
  /// 활동을 완료한 뒤에만 조회 결과를 돌려줄 수 있도록 보관한다.
  var resumeLookup: CheckedContinuation<Void, Never>?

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
    if self.fails {
      throw Failure()
    }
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
    /// 조회를 시작할 때의 목록으로 늦게 도착하는 응답을 재현한다.
    let identifiers = Array(self.requests.keys) + ["unrelated"]

    if self.pauseLookup {
      await withCheckedContinuation { self.resumeLookup = $0 }
    }

    return identifiers
  }
}

#if DEBUG
/// 테스트가 실제로 등록한 요청에서만 개발용 사본을 만든다.
extension TestCenter: DebugReminderCenter {
  /// 시각과 문구가 포함된 대기 요청을 반환한다.
  ///
  /// - Returns: 기기 대기열을 대신하는 메모리의 예약 목록이다.
  func pendingRequests() async -> [UNNotificationRequest] {
    Array(self.requests.values)
  }
}
#endif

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
      self.reminder(.tenBefore),
      self.reminder(.custom, custom: self.end.addingTimeInterval(-20)),
      self.reminder(.custom, custom: self.end.addingTimeInterval(300))
    ]

    /// 잠금 화면에서 사용자에게 가장 먼저 보이는 제목이다.
    let titles = [
      "활동 종료 시간이에요",
      "활동 종료 시간이에요",
      "활동 종료 5분 전",
      "활동 종료 10분 전",
      "곧 활동이 끝나요",
      "활동 종료 예정 시간이 지났어요"
    ]

    precondition(reminders.count == titles.count)
    for (index, reminder) in reminders.enumerated() {
      /// 같은 실행에 새 예약을 저장한 결과다.
      let status = await service.schedule(reminder, executionID: self.id)

      precondition(status == .scheduled && center.requests.count == 1)

      /// 다른 종류의 알림을 제외한 예약 목록이다.
      let pending = await service.pendingIdentifiers()

      precondition(pending == ["routus.activity." + self.id.uuidString])
      guard
        let request = center.requests[reminder.identifier],
        let trigger = request.trigger as? UNCalendarNotificationTrigger
      else {
        preconditionFailure("활동 예약 누락")
      }

      precondition(!trigger.repeats && trigger.dateComponents.date == reminder.fireAt)
      precondition(request.content.userInfo["executionID"] as? String == self.id.uuidString)
      precondition(request.content.title == titles[index])
      precondition(request.content.body.contains(index == 1 ? "14:42" : "14:40"))
      precondition(!request.content.body.contains("테스트"))
    }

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

  /// 앱 복원 시 예약 목록 응답이 늦어도 완료한 활동의 알림은 먼저 제거한다.
  static func checkCancellationDuringLookup() async {
    /// 예약 등록은 즉시 끝내고 목록 조회만 보류한다.
    let center = TestCenter()
    center.pauseLookup = true

    /// 앱 복원과 활동 완료가 같은 알림 서비스를 사용한다.
    let service = LocalActivityNotificationService(center: center, now: { center.now })

    /// 취소할 예약을 먼저 등록한다.
    let reminder = self.reminder(.end)

    /// 실제로 등록한 알림이 없으면 취소가 성공한 것으로 오인할 수 있다.
    let status = await service.schedule(reminder, executionID: self.id)

    precondition(status == .scheduled && center.requests[reminder.identifier] != nil)

    /// 활동 완료보다 먼저 시작한 복원용 조회다.
    let lookup = Task { await service.pendingIdentifiers() }

    /// 등록된 알림을 취소하지 못해도 검사 자체는 종료한다.
    let limit = ContinuousClock.now + .seconds(3)
    while center.resumeLookup == nil {
      precondition(.now < limit, "예약 목록 조회 시작 시간 초과")

      await Task.yield()
    }

    /// 복원 응답 전에 처리해야 하는 실행별 취소다.
    let cancellation = Task { await service.cancel(executionID: self.id) }
    while center.requests[reminder.identifier] != nil && .now < limit {
      await Task.yield()
    }

    /// 뒤늦은 조회 응답이 예약을 되살리는지도 확인한다.
    let removedBeforeResponse = center.requests[reminder.identifier] == nil
    center.resumeLookup?.resume()
    center.resumeLookup = nil

    _ = await lookup.value

    await cancellation.value

    precondition(removedBeforeResponse, "복원용 조회가 활동 완료 알림 취소를 막음")
    precondition(center.requests[reminder.identifier] == nil)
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

  #if DEBUG
  /// 실제 활동과 테스트의 교체와 취소가 서로에게 영향을 주지 않는지 확인한다.
  static func checkDebugReminder() async {
    /// 활동 예약과 개발용 예약이 공유하는 테스트 대기열이다.
    let center = TestCenter()
    /// 활동 알림을 먼저 등록한다.
    let service = LocalActivityNotificationService(center: center, now: { center.now })

    _ = await service.schedule(self.reminder(.fiveBefore), executionID: self.id)

    /// 테스트 전후 동일한 예약이어야 하는 활동 알림이다.
    let original = center.requests
    guard
      original.count == 1,
      let source = original.values.first?.content
    else {
      preconditionFailure("원본 활동 예약 누락")
    }

    /// 권한 거부와 실패를 순차적으로 재현한다.
    let debug = DebugReminder(center: center)

    /// 이전 활동의 본문은 다른 활동의 미리보기에 표시하지 않는다.
    let unrelated = await debug.preview(executionID: UUID())

    precondition(unrelated.original == nil && unrelated.test == nil)
    precondition(!unrelated.message.contains(source.body))

    /// 허용된 두 시간 이외의 값은 거절한다.
    let invalid = await debug.schedule(seconds: 15, executionID: self.id)

    precondition(invalid == .failed && center.requests == original)

    /// 첫 확인 이후 기기 응답이 오는 동안 활동이 끝난 상황이다.
    var checks = 0

    /// 종료한 활동을 복사하지 않는지 확인한다.
    let ended = await debug.schedule(seconds: 10, executionID: self.id) { id in
      checks += 1
      return checks == 1 && id == self.id
    }

    precondition(ended == .off && checks == 2 && center.requests == original)

    /// 실행이 없거나 이전 활동의 예약만 있으면 가짜 알림을 만들지 않는다.
    let empty = await debug.schedule(seconds: 10, executionID: nil)

    /// 다른 활동의 실행 번호다.
    let stale = await debug.schedule(seconds: 10, executionID: UUID())

    precondition(empty == .off && stale == .off && center.requests == original)
    center.allowed = false

    /// 권한 거부 결과다.
    let denied = await debug.schedule(seconds: 10, executionID: self.id)

    precondition(denied == .denied && center.requests == original)
    center.allowed = true
    center.fails = true

    /// 센터 등록 실패 결과다.
    let failed = await debug.schedule(seconds: 30, executionID: self.id)

    precondition(failed == .failed && center.requests == original)
    center.fails = false
    for seconds in [10, 30] {
      /// 직전 테스트가 있다면 새 시간으로 교체해야 한다.
      let result = await debug.schedule(seconds: seconds, executionID: self.id)

      guard
        let request = center.requests[DebugReminder.identifier],
        let trigger = request.trigger as? UNTimeIntervalNotificationTrigger
      else {
        preconditionFailure("테스트 예약 누락")
      }

      precondition(result == .scheduled && center.requests.count == 2)
      precondition(!trigger.repeats && trigger.timeInterval == Double(seconds))
      precondition(request.content.userInfo[ActivityReminder.executionIDKey] == nil)
      precondition(request.content.title == "(개발용) " + source.title)
      precondition(request.content.body == source.body && request.content.body.contains("14:40"))
      precondition(request.content.subtitle == source.subtitle)

      /// 원본 안내 문구와 별도의 테스트 전달 시각을 함께 확인한다.
      let preview = await debug.preview(executionID: self.id)

      precondition(preview.original?.content == source && preview.test == request)
      precondition(preview.message.contains(source.title) && preview.message.contains(source.body))
      precondition(preview.message.contains("테스트 · "))
      precondition(!preview.message.contains(self.id.uuidString))

      /// 활동 복원 시 테스트 예약은 조회 대상에서 제외한다.
      let pending = await service.pendingIdentifiers()

      precondition(pending == Set(original.keys))
    }

    await debug.cancel()

    precondition(center.requests == original)

    /// 취소 후에도 원본은 남고 테스트 시각만 사라진다.
    let remaining = await debug.preview(executionID: self.id)

    precondition(remaining.original != nil && remaining.test == nil)
    precondition(!remaining.message.contains("테스트 · "))

    /// 앱 업데이트 전 예약처럼 현재 생성 규칙과 다른 문구도 그대로 복사한다.
    let legacy = UNMutableNotificationContent()
    legacy.title = "Routus 활동 알림"
    legacy.body = "활동 종료 예정 시각이에요. 활동을 마쳤는지 확인해 주세요."
    /// 내용이 바뀐 같은 실행의 새 원본이다.
    let identifier = ActivityReminder.identifier(for: self.id)
    center.requests[identifier] = UNNotificationRequest(
      identifier: identifier,
      content: legacy,
      trigger: original[identifier]?.trigger
    )

    _ = await debug.schedule(seconds: 10, executionID: self.id)

    /// 다시 예약한 직후 복제한 알림이다.
    let copy = center.requests[DebugReminder.identifier]?.content
    precondition(copy?.title == "(개발용) " + legacy.title && copy?.body == legacy.body)
    center.remove(identifier)

    await debug.cancel()

    /// 원본이 이미 전달되거나 취소된 경우다.
    let missing = await debug.schedule(seconds: 10, executionID: self.id)

    precondition(missing == .off && center.requests.isEmpty)
    print("개발용 알림 통과 · 원문 복사, 원본 누락, 권한 거부, 등록 실패, 10초·30초 교체, 활동 예약 보호")
  }
  #endif

  /// 전체 검사를 실행한다.
  static func main() async {
    #if DEBUG
    await self.checkDebugReminder()
    #endif
    self.checkModes()

    await self.checkRequests()

    await self.checkFailures()

    await self.checkCancellation()

    await self.checkCancellationDuringLookup()

    print("활동 알림 통과 · 선택, 예약 교체, 시각 검증, 권한, 재시도, 취소")
  }
}
