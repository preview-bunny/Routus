import Foundation

/// 진행 중인 한 실행에 대해서만 사용자가 직접 입력한 결과를 저장한다.
@MainActor
final class ActivityReviewViewModel {
  /// 완료하거나 취소할 때 화면에서 구분할 오류다.
  enum Issue: Error {
    /// 실제 활동 시간은 1~180분이어야 한다.
    case minutes
    /// 지출은 비워 두거나 0 이상의 원 단위 정수를 입력한다.
    case cost
    /// 평가가 선택되지 않았다.
    case rating
    /// 이미 끝났거나 다른 실행으로 교체되었다.
    case changed
  }

  /// 화면을 열 때 선택한 실행이며 저장 직전에도 식별자를 대조한다.
  let execution: ActivityExecution
  /// 선택하지 않은 평가는 기본값을 적용하지 않는다.
  var rating: ActivityCompletion.Rating?
  /// 진행 상태와 완료 내역을 함께 보관한다.
  private let store: ActivityStore
  /// 저장 후 해당 실행의 예약만 해제한다.
  private let cancelReminder: (UUID) async -> Void
  /// 완료 또는 취소에 성공한 실행을 진행 카드에 전달한다.
  private let didFinish: (UUID) -> Void
  /// 저장 직후부터 늦게 들어오는 중복 입력을 무시한다.
  private var finished = false

  /// 진행 카드나 만료 확인에서 선택한 실행에 필요한 서비스를 받는다.
  ///
  /// - Parameters:
  ///   - execution: 사용자가 확인할 실행이다.
  ///   - store: 진행 카드와 공유하는 저장소다.
  ///   - cancelReminder: 실행 ID에 연결된 예약을 취소한다.
  ///   - didFinish: 처리한 실행 ID를 받아 화면 상태를 갱신한다.
  init(
    execution: ActivityExecution,
    store: ActivityStore,
    cancelReminder: @escaping (UUID) async -> Void,
    didFinish: @escaping (UUID) -> Void
  ) {
    self.execution = execution
    self.store = store
    self.cancelReminder = cancelReminder
    self.didFinish = didFinish
  }

  /// 입력 도중과 저장 직전에 같은 규칙으로 필수 값과 선택 지출을 검증한다.
  ///
  /// - Parameters:
  ///   - minutes: 이동 시간을 뺀 활동 시간(분)이다.
  ///   - cost: 지출 금액(원)이며 비워 두면 기록하지 않는다.
  /// - Returns: 저장할 분 단위 시간, 원 단위 선택 지출, 사용자가 선택한 평가다.
  /// - Throws: 입력 범위를 벗어나거나 평가가 누락되면 해당 항목을 전달한다.
  func validatedInput(
    minutes: String,
    cost: String
  ) throws(Issue) -> (minutes: Int, cost: Int?, rating: ActivityCompletion.Rating) {
    /// 사용자가 입력한 실제 현장 시간이다.
    let duration = minutes.trimmingCharacters(in: .whitespacesAndNewlines)
    guard duration.allSatisfy(\.isNumber), let value = Int(duration), (1...180).contains(value)
    else { throw Issue.minutes }
    /// 공란을 무료와 구분하기 위해 숫자 변환 전에 공백을 제거한다.
    let amount = cost.trimmingCharacters(in: .whitespacesAndNewlines)
    guard amount.isEmpty || (amount.allSatisfy(\.isNumber) && Int(amount) != nil)
    else { throw Issue.cost }
    guard let rating = self.rating else { throw Issue.rating }
    return (value, Int(amount), rating)
  }

  /// 실제 현장 시간과 지출을 사용자가 확인한 시각에 한 번만 저장한다.
  ///
  /// - Parameters:
  ///   - minutes: 도보를 제외한 실제 시간이며 단위는 분이다.
  ///   - cost: 실제 지출이며 단위는 원이고 공란은 미입력이다.
  ///   - date: 완료 버튼을 누른 시각이다.
  /// - Throws: 필수 값이 없거나 입력 범위, 실행 확인 또는 저장에 문제가 있으면 발생한다.
  func complete(
    minutes: String,
    cost: String,
    at date: Date
  ) async throws {
    /// 화면의 저장 가능 여부와 같은 기준을 적용한다.
    let input = try self.validatedInput(minutes: minutes, cost: cost)
    guard let completion = ActivityCompletion(
      executionID: self.execution.executionID,
      completedAt: date,
      actualMinutes: input.minutes,
      actualCostKRW: input.cost,
      rating: input.rating
    ) else { throw Issue.minutes }
    try await self.finish(completion)
  }

  /// 명시적으로 취소한 활동은 기록과 통계에 남기지 않는다.
  ///
  /// - Throws: 진행 상태가 달라졌거나 변경을 저장하지 못하면 발생한다.
  func cancel() async throws {
    try await self.finish(nil)
  }

  /// 기록과 진행 상태를 먼저 저장하고 성공한 경우에만 알림을 해제한다.
  ///
  /// - Parameter completion: 완료 입력이며 활동 취소 시 nil이다.
  /// - Throws: 실행 불일치 또는 저장 실패를 호출자에게 전달한다.
  private func finish(_ completion: ActivityCompletion?) async throws {
    /// 새로 교체된 활동의 예약을 지우지 않기 위한 원래 실행 번호다.
    let id = self.execution.executionID
    guard !self.finished, try self.store.activeExecution()?.executionID == id else {
      throw Issue.changed
    }
    if let completion {
      try self.store.complete(completion)
    } else {
      try self.store.cancel(executionID: id)
    }
    self.finished = true
    self.didFinish(id)
    await self.cancelReminder(id)
  }
}
