import Foundation

/// 종료 알림 설정에서 고르는 기준 시각이다.
enum ReminderChoice: String, CaseIterable {
  /// 활동 종료 시각에 알린다.
  case end
  /// 활동 종료 10분 전에 알린다.
  case tenBefore
  /// 활동 종료 5분 전에 알린다.
  case fiveBefore
  /// 자투리 시간 마감 5분 전에 알린다.
  case deadlineFiveBefore
  /// 사용자가 고른 절대 시각에 알린다.
  case custom
  /// 알림을 예약하지 않는다.
  case off

  /// 선택한 기준에서 한 번만 예약할 시각을 계산한다.
  ///
  /// - Parameters:
  ///   - plan: 결정 시각을 기준으로 확인한 일정이다.
  ///   - custom: 직접 입력한 시각이다.
  /// - Returns: 예약 시각이며 끄기를 선택하면 nil이다.
  func fireDate(for plan: ActivityExecution.Schedule, custom: Date) -> Date? {
    switch self {
    case .end: return plan.endAt
    case .tenBefore: return plan.endAt.addingTimeInterval(-600)
    case .fiveBefore: return plan.endAt.addingTimeInterval(-300)
    case .deadlineFiveBefore: return plan.deadline.addingTimeInterval(-300)
    case .custom: return custom
    case .off: return nil
    }
  }
}

/// 결정을 저장하기 전에만 편집하고, 저장 후 최신 알림 응답을 반영한다.
@MainActor
final class ActivityDecisionViewModel {
  /// 설정 화면에서 재확인이 필요한 사유다.
  enum Issue: Error {
    /// 뒤늦게 도착한 응답이거나 다른 활동으로 교체되었다.
    case changed
    /// 현재 출발하면 승인한 일정을 진행할 수 없다.
    case expired
    /// 예약 시각이 지났거나 마감보다 늦다.
    case invalidTime
    /// 이미 저장을 진행하고 있거나 완료했다.
    case duplicate
    /// 저장은 끝났지만 예약 결과를 기록하지 못했다.
    case statusWrite
  }

  /// 기기 알림 담당자가 제공하는 작업과 지도 갱신을 연결한다.
  struct Services {
    /// 앱에서 공유하는 활동 저장소다.
    let store: ActivityStore
    /// 기존 실행의 알림을 제거한다.
    let cancel: (UUID) async -> Void
    /// 알림을 켠 경우에만 권한 확인 및 예약을 요청한다.
    let schedule: (ActivityExecution) async -> String
    /// 저장된 상태가 달라질 때 진행 카드에 알린다.
    let didChange: (ActivityExecution) -> Void
  }

  /// 결정 버튼을 누른 시각의 활동과 일정이다.
  let draft: ActivityExecution
  /// 화면을 열 때 확인한 기존 활동이며 교체 확인에 사용한다.
  let previous: ActivityExecution?
  /// 테스트용 저장소에서만 실행하는지 나타낸다.
  let isPreview: Bool
  /// 현재 선택한 알림 방식이다.
  var choice: ReminderChoice
  /// 직접 선택한 알림 시각이다.
  var customDate: Date
  /// 첫 저장과 재시도의 중복 탭을 막는다.
  private(set) var isSaving = false
  /// 저장된 실행과 예약 응답을 추적한다.
  private(set) var saved: ActivityExecution?
  /// 예약과 저장을 담당하는 동작이다.
  private let services: Services
  /// 현재 출발해도 가능한지 시간 담당 서비스에서 다시 판정한다.
  private let canStart: (Date) -> Bool

  /// 현재 실행의 알림만 수정하는지 나타낸다.
  var isEditing: Bool { self.previous?.executionID == self.draft.executionID }

  /// 임시 설정을 열며 이 단계에서는 기존 활동이나 예약을 변경하지 않는다.
  ///
  /// - Parameters:
  ///   - draft: 결정 시각에 검증한 새 실행 또는 알림을 바꿀 기존 실행이다.
  ///   - services: 저장 및 알림 연동 동작이다.
  ///   - isPreview: 실제 기기 알림을 사용하지 않는 미리보기 여부다.
  ///   - canStart: 저장 직전 시각을 기준으로 활동 가능 여부를 확인한다.
  /// - Throws: 기존 진행 정보를 읽을 수 없으면 발생한다.
  init(
    draft: ActivityExecution,
    services: Services,
    isPreview: Bool = false,
    canStart: @escaping (Date) -> Bool
  ) throws {
    self.draft = draft
    self.services = services
    self.isPreview = isPreview
    self.canStart = canStart
    self.previous = try services.store.activeExecution()
    self.choice = ReminderChoice(rawValue: draft.reminder.mode) ?? .end
    self.customDate = draft.reminder.fireAt ?? draft.schedule.endAt
  }

  /// 알림을 끄거나 현재보다 늦고 마감 이하인 시각만 허용한다.
  ///
  /// - Parameters:
  ///   - choice: 확인할 알림 기준이다.
  ///   - now: 현재 시각이다.
  /// - Returns: 알림 선택을 저장할 수 있으면 참이다.
  func allows(_ choice: ReminderChoice, at now: Date) -> Bool {
    guard
      let date = choice.fireDate(for: self.draft.schedule, custom: self.customDate)
    else {
      return choice == .off
    }

    return now < date && date <= self.draft.schedule.deadline
  }

  /// 활동 저장에 성공한 다음 기존 알림을 취소하고 새 예약을 요청한다.
  ///
  /// - Parameters:
  ///   - now: 저장 또는 재시도를 누른 시각이다.
  ///   - replacing: 사용자가 교체에 동의한 기존 실행 ID다.
  /// - Returns: 현재 실행의 최종 알림 상태 코드다.
  /// - Throws: 일정 만료, 저장 실패, 중복 제출 또는 이전 실행의 응답일 때 발생한다.
  func save(at now: Date, replacing: UUID? = nil) async throws -> String {
    guard
      !self.isSaving
    else {
      throw Issue.duplicate
    }

    self.isSaving = true
    defer { self.isSaving = false }
    /// 현재 저장소와 화면을 열 당시의 실행을 대조한다.
    let current = try self.services.store.activeExecution()
    /// 새 예약 시도마다 다른 요청 번호를 부여한다.
    var next = self.draft
    if let saved = self.saved {
      guard
        saved.reminder.status == "failed"
      else {
        throw Issue.duplicate
      }
      guard
        current == saved
      else {
        throw Issue.changed
      }

      next = saved
    } else {
      guard
        current == self.previous
      else {
        throw Issue.changed
      }

      if self.isEditing {
        guard
          current == self.draft
        else {
          throw Issue.changed
        }
      } else {
        guard
          current?.executionID == replacing
        else {
          throw Issue.changed
        }
        guard
          self.canStart(now)
        else {
          throw Issue.expired
        }
      }
    }
    guard
      self.allows(self.choice, at: now)
    else {
      throw Issue.invalidTime
    }

    next.reminder = .init(
      requestID: UUID(),
      identifier: "routus.activity." + next.executionID.uuidString,
      mode: self.choice.rawValue,
      fireAt: self.choice.fireDate(for: next.schedule, custom: self.customDate),
      status: self.choice == .off ? "off" : nil
    )
    if self.isEditing || self.saved != nil {
      try self.services.store.update(next)
    } else {
      try self.services.store.replace(next, replacing: replacing)
    }
    self.saved = next
    self.services.didChange(next)
    if let current {
      await self.services.cancel(current.executionID)
    }
    guard
      try self.services.store.activeExecution() == next
    else {
      throw Issue.changed
    }
    guard
      next.reminder.fireAt != nil
    else {
      return "off"
    }

    /// 늦은 응답이 새 활동의 상태를 덮지 않도록 요청 번호까지 대조한다.
    let result = await self.services.schedule(next)

    guard
      try self.services.store.activeExecution() == next
    else {
      throw Issue.changed
    }

    next.reminder.status = result

    do {
      try self.services.store.update(next)
    } catch {
      throw Issue.statusWrite
    }

    self.saved = next
    self.services.didChange(next)
    return result
  }
}
