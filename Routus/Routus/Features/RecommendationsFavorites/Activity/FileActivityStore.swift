import Foundation

/// 진행 상태와 완료 기록을 하나의 파일로 교체해 중간 상태가 저장되지 않도록 한다.
///
/// 앱에서 한 인스턴스를 공유한다. 저장에 실패하면 메모리와 기존 파일을 유지한다.
@MainActor
final class FileActivityStore {
  /// 앱 통합 시 진행 카드와 마이페이지가 함께 사용하는 기본 저장소다.
  static let shared = Result { try FileActivityStore() }

  /// 다른 실행이나 오래된 예약 결과가 최신 상태를 덮지 않도록 한다.
  enum StoreError: Error {
    /// 진행 중인 실행과 일치하지 않거나 이미 처리한 실행이다.
    case staleExecution
    /// 해당 실행의 예약 요청이 이미 변경되었다.
    case staleReminder
  }

  /// 한 번에 기록할 저장 단위다.
  private struct State: Codable {
    /// 진행 중인 실행은 최대 한 건이다.
    var active: ActivityExecution?
    /// 이전 저장 파일에서는 누락되는 개인화 설정이다.
    var preferences: ActivityPreferences?
    /// 완료 기록에는 출발지 좌표와 알림 정보를 남기지 않는다.
    var history: [ActivityRecord] = []
  }

  /// 즐겨찾기 데이터베이스와 분리된 저장 경로다.
  private let fileURL: URL
  /// 마지막으로 저장에 성공한 상태다.
  private var state: State

  /// 취향 동의 값이 실제로 저장된 뒤 상세 설명을 갱신하기 위한 알림이다.
  static let preferencesDidChange = Notification.Name("Routus.activityPreferencesDidChange")

  /// 추천 요청 직전에 확인할 기기 내 동의 상태다.
  var usesPreferences: Bool { self.state.preferences?.enabled == true }

  /// 대기 중 선택한 활동으로 앱을 종료하면 사라진다.
  var pendingActivity: RecommendationCriteria.Activity?

  /// 동의 변경을 저장하고 철회 시 임시 답변을 비운다.
  ///
  /// - Parameter enabled: 취향 반영 동의 여부다.
  /// - Throws: 기기에 변경을 저장하지 못하면 발생한다.
  func setPreferencesEnabled(_ enabled: Bool) throws {
    /// 기존 신호와 삭제 기준은 유지한다.
    var preferences = self.state.preferences ?? ActivityPreferences()
    preferences.enabled = enabled
    /// 쓰기에 성공해야 화면에 반영할 상태다.
    var next = self.state
    next.preferences = preferences
    try self.persist(next)
    if !enabled {
      self.pendingActivity = nil
    }
  }

  /// 진행 활동과 예약을 보존한 채 기록과 취향을 함께 초기화한다.
  ///
  /// - Parameter date: 이전 즐겨찾기 가점을 차단할 삭제 시각이다.
  /// - Throws: 기록 파일을 교체하지 못하면 발생한다.
  func clearHistory(at date: Date = Date()) throws {
    /// 진행 중인 실행은 예약 정보와 함께 유지한다.
    var next = State()
    next.active = self.state.active
    next.preferences = ActivityPreferences(clearedAt: date)
    try self.persist(next)
    self.pendingActivity = nil
  }

  /// 동의한 사용자에게만 관심 없음 신호를 기록한다.
  ///
  /// - Parameters:
  ///   - place: 이번 탐색에서 숨긴 장소다.
  ///   - date: 사용자가 선택한 시각이다.
  /// - Throws: 신호를 저장하지 못하면 발생한다.
  func dismissRecommendation(_ place: Place, at date: Date = Date()) throws {
    guard
      var preferences = self.state.preferences,
      preferences.enabled,
      preferences.dismiss(place, at: date)
    else {
      return
    }

    /// 저장에 성공한 경우만 적용할 최신 신호다.
    var next = self.state
    next.preferences = preferences
    try self.persist(next)
  }

  /// 동의한 경우에만 최신 저장 활동과 완료 기록에서 선호 유형을 계산한다.
  ///
  /// - Parameters:
  ///   - favorites: 활동별 저장 시각을 읽을 즐겨찾기 저장소다.
  ///   - date: 최근 90일을 계산하는 기준 시각이다.
  /// - Returns: 양수인 상위 두 유형 또는 요청에서 생략할 nil이다.
  /// - Throws: 저장 활동을 읽을 수 없을 때 발생한다.
  func preferredTypes(from favorites: CoreDataFavoritesStore, at date: Date) throws -> [String]? {
    guard
      let preferences = self.state.preferences,
      preferences.enabled
    else {
      return nil
    }

    return try preferences.rankedTypes(
      history: self.state.history,
      saved: favorites.savedActivityTypes(),
      at: date
    )
  }

  /// 기존 기록을 읽고 파일이 없는 경우만 빈 상태로 시작한다.
  ///
  /// - Parameter fileURL: 직접 지정할 저장 파일이며 생략하면 앱 지원 경로를 사용한다.
  /// - Throws: 디렉터리를 만들거나 기존 기록을 읽고 해석하지 못하면 발생한다.
  init(
    fileURL: URL = URL.applicationSupportDirectory.appendingPathComponent("Activities.json")
  ) throws {
    self.fileURL = fileURL
    try FileManager.default.createDirectory(
      at: fileURL.deletingLastPathComponent(),
      withIntermediateDirectories: true
    )
    if FileManager.default.fileExists(atPath: fileURL.path) {
      self.state = try JSONDecoder().decode(State.self, from: Data(contentsOf: fileURL))
    } else {
      self.state = State()
    }
  }

  /// 변경 결과를 저장한 뒤에만 현재 상태를 교체한다.
  ///
  /// - Parameter next: 저장할 새 상태다.
  /// - Throws: 인코딩 또는 파일 교체에 실패하면 발생한다.
  private func persist(_ next: State) throws {
    try JSONEncoder().encode(next).write(to: self.fileURL, options: .atomic)
    /// 저장 실패와 동의에 영향을 주지 않는 변경은 알리지 않는다.
    let previousConsent = self.usesPreferences
    self.state = next
    if self.usesPreferences != previousConsent {
      NotificationCenter.default.post(name: Self.preferencesDidChange, object: self)
    }
  }

  /// 최신 완료 기록부터 반환한다.
  ///
  /// - Returns: 완료 시각 내림차순의 기록이다.
  func records() -> [ActivityRecord] {
    self.state.history.sorted { $0.completion.completedAt > $1.completion.completedAt }
  }

  /// 진행 중인 활동과 취향 설정을 유지하고 완료한 실행 한 건만 삭제한다.
  ///
  /// - Parameter executionID: 삭제를 확인한 방문의 실행 식별자다.
  /// - Throws: 이미 삭제된 기록이거나 파일 교체에 실패하면 발생한다.
  func deleteRecord(executionID: UUID) throws {
    guard
      let index = self.state.history.firstIndex(where: { record in
        record.completion.executionID == executionID
      })
    else {
      throw StoreError.staleExecution
    }

    /// 파일 저장이 끝날 때까지 기존 기록과 통계를 유지할 복사본이다.
    var next = self.state
    next.history.remove(at: index)
    try self.persist(next)
  }

  /// 완료 시각과 금액을 유지하고 선택한 실행의 평가만 교체한다.
  ///
  /// - Parameters:
  ///   - rating: 사용자가 다시 선택한 평가다.
  ///   - executionID: 목록에서 선택한 완료 기록의 실행 번호다.
  /// - Throws: 기록이 삭제되었거나 변경 사항을 저장할 수 없으면 발생한다.
  func updateRating(_ rating: ActivityCompletion.Rating, executionID: UUID) throws {
    guard
      let index = self.state.history.firstIndex(where: { record in
        record.completion.executionID == executionID
      })
    else {
      throw StoreError.staleExecution
    }
    guard self.state.history[index].completion.rating != rating else { return }

    /// 저장에 실패해도 원래 평가를 유지할 복사본이다.
    var next = self.state
    next.history[index].completion.rating = rating
    try self.persist(next)
  }

  /// 마지막으로 요청한 예약의 결과만 현재 실행에 반영한다.
  ///
  /// - Parameters:
  ///   - status: 알림 서비스가 반환한 예약 결과 코드다.
  ///   - executionID: 예약을 요청한 실행 ID다.
  ///   - requestID: 같은 실행에서 마지막으로 시도한 알림 요청의 ID다.
  /// - Throws: 실행이나 요청이 바뀌었거나 결과를 저장할 수 없으면 발생한다.
  func applyReminderStatus(_ status: String, executionID: UUID, requestID: UUID) throws {
    guard
      var active = self.state.active,
      active.executionID == executionID
    else {
      throw StoreError.staleExecution
    }
    guard
      active.reminder.requestID == requestID
    else {
      throw StoreError.staleReminder
    }

    active.reminder.status = status
    try self.update(active)
  }
}

// MARK: - ActivityStore

/// 진행 중인 실행 ID를 대조하고 완료와 취소를 구분한다.
extension FileActivityStore: ActivityStore {
  /// 마지막으로 저장한 진행 상태를 반환한다.
  ///
  /// - Returns: 저장된 실행 또는 진행 중인 활동이 없을 때 nil이다.
  func activeExecution() -> ActivityExecution? {
    self.state.active
  }

  /// 기존 실행을 새 실행으로 교체한다.
  ///
  /// - Parameters:
  ///   - execution: 새로 결정한 활동이다.
  ///   - previousID: 교체할 기존 실행 ID다.
  /// - Throws: 이전 실행이 일치하지 않거나 ID가 중복되거나 저장에 실패하면 발생한다.
  func replace(_ execution: ActivityExecution, replacing previousID: UUID?) throws {
    guard
      self.state.active?.executionID == previousID,
      execution.executionID != previousID,
      !self.state.history.contains(where: { $0.completion.executionID == execution.executionID })
    else {
      throw StoreError.staleExecution
    }

    /// 기존 완료 기록을 보존하는 새 상태다.
    var next = self.state
    next.active = execution
    try self.persist(next)
  }

  /// 동일한 활동의 변경 사항을 저장한다.
  ///
  /// - Parameter execution: 변경할 진행 정보다.
  /// - Throws: 다른 실행이나 다른 장소·활동이면 거부하며 저장 오류를 전달한다.
  func update(_ execution: ActivityExecution) throws {
    guard
      let active = self.state.active,
      active.executionID == execution.executionID,
      active.placeID == execution.placeID,
      active.activityID == execution.activityID
    else {
      throw StoreError.staleExecution
    }

    /// 현재 실행을 갱신한 상태다.
    var next = self.state
    next.active = execution
    try self.persist(next)
  }

  /// 진행 중인 실행을 완료 기록으로 이동한다.
  ///
  /// - Parameter completion: 현재 실행에 대한 사용자 입력이다.
  /// - Throws: 이미 완료했거나 현재 실행이 다르거나 파일을 쓸 수 없으면 발생한다.
  func complete(_ completion: ActivityCompletion) throws {
    guard
      let active = self.state.active,
      active.executionID == completion.executionID
    else {
      throw StoreError.staleExecution
    }

    /// 진행 해제와 완료 기록을 함께 반영할 상태다.
    var next = self.state
    next.history.append(ActivityRecord(
      placeID: active.placeID,
      placeName: active.placeName,
      activityID: active.activityID,
      activityName: active.activityName,
      activityType: active.activityType,
      completion: completion
    ))
    next.active = nil
    try self.persist(next)
  }

  /// 취소한 활동은 통계에 포함하지 않는다.
  ///
  /// - Parameter executionID: 진행 중인 실행 ID다.
  /// - Throws: 현재 실행이 달라졌거나 취소 저장에 실패하면 발생한다.
  func cancel(executionID: UUID) throws {
    guard
      self.state.active?.executionID == executionID
    else {
      throw StoreError.staleExecution
    }

    /// 완료 기록을 그대로 유지하고 진행만 해제한 상태다.
    var next = self.state
    next.active = nil
    try self.persist(next)
  }

  /// 완료한 활동을 서울 기준 월별로 집계한다.
  ///
  /// - Parameter date: 조회할 월에 속하는 날짜다.
  /// - Returns: 해당 월의 집계 결과다.
  func monthlySummary(containing date: Date) -> MonthlySummary {
    MonthlySummary(containing: date, history: self.state.history.map { record in
      (record.placeID, record.activityType, record.completion)
    })
  }
}
