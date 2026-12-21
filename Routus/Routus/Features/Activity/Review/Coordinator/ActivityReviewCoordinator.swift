import UIKit

/// 진행 카드의 선택과 앱 재실행 시 미완료 확인에 같은 입력 화면을 사용한다.
@MainActor
final class ActivityReviewCoordinator {
  /// 진행 중인 활동을 보관하는 공용 저장소다.
  private let store: ActivityStore
  /// 완료 또는 취소한 실행의 예약을 해제한다.
  private let cancelReminder: (UUID) async -> Void
  /// 처리 직후 진행 화면에 실행 ID를 전달한다.
  private let didFinish: (UUID) -> Void
  /// 같은 앱 실행에서 닫은 확인창을 다시 띄우지 않는다.
  private var promptedID: UUID?

  /// 완료 화면과 진행 화면이 같은 저장소를 사용하도록 준비한다.
  ///
  /// - Parameters:
  ///   - store: 진행 카드의 저장소다.
  ///   - cancelReminder: 저장 후 해당 실행의 예약을 해제하는 동작이다.
  ///   - didFinish: 저장 후 해당 실행의 카드를 갱신하는 동작이다.
  init(
    store: ActivityStore,
    cancelReminder: @escaping (UUID) async -> Void,
    didFinish: @escaping (UUID) -> Void
  ) {
    self.store = store
    self.cancelReminder = cancelReminder
    self.didFinish = didFinish
  }

  /// 사용자가 선택한 실행과 현재 실행이 같은 경우에만 전환을 준비한다.
  ///
  /// - Parameter id: 진행 카드나 알림에서 선택한 실행 번호다.
  /// - Returns: 완료 입력 상태이며 이전 실행이거나 이미 종료했다면 nil이다.
  /// - Throws: 진행 상태를 읽을 수 없으면 발생한다.
  func model(for id: UUID) throws -> ActivityReviewViewModel? {
    guard
      let current = try self.store.activeExecution(),
      current.executionID == id
    else {
      return nil
    }

    return ActivityReviewViewModel(
      execution: current,
      store: self.store,
      cancelReminder: self.cancelReminder,
      didFinish: self.didFinish
    )
  }

  /// 재실행 시 종료 예정 시각에 도달했다면 입력 화면만 열고 결정을 기다린다.
  ///
  /// - Parameters:
  ///   - presenter: 다른 시트를 표시하지 않는 진행 화면이다.
  ///   - date: 종료 예정 시각과 비교할 현재 시각이다.
  /// - Throws: 진행 상태를 읽을 수 없으면 발생한다.
  func askIfOverdue(from presenter: UIViewController, at date: Date) throws {
    guard
      presenter.presentedViewController == nil,
      let current = try self.store.activeExecution(),
      current.schedule.endAt <= date,
      current.executionID != self.promptedID,
      let model = try self.model(for: current.executionID)
    else {
      return
    }

    /// 실행 시점에 미완료 상태가 확인된 경우에만 생성하는 시트다.
    let screen = UIStoryboard(name: "ActivityReview", bundle: nil)
      .instantiateViewController(identifier: "ActivityReview") as ActivityReviewViewController

    self.prepare(screen, with: model, at: date)
    presenter.present(screen, animated: true)
  }

  /// 스토리보드로 생성한 완료 화면에 실행을 전달한다.
  ///
  /// - Parameters:
  ///   - screen: 직접 완료 또는 종료 확인 화면이다.
  ///   - model: 진행 상태를 대조한 입력 상태다.
  ///   - date: 종료 후 확인 여부를 판단할 화면 진입 시각이다.
  func prepare(
    _ screen: ActivityReviewViewController,
    with model: ActivityReviewViewModel,
    at date: Date = Date()
  ) {
    // 알림을 눌러 연 완료 화면도 닫은 직후 자동으로 다시 열지 않는다.
    if model.execution.schedule.endAt <= date {
      self.promptedID = model.execution.executionID
    }
    screen.viewModel = model
    screen.sheetPresentationController?.prefersGrabberVisible = true
  }
}
