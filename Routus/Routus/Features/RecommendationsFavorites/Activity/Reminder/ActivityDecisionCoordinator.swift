import UIKit

/// 사용자가 결정한 장소와 시각을 스토리보드 설정 시트에 한 번 전달한다.
@MainActor
final class ActivityDecisionCoordinator {
  /// 저장이 끝나면 설정 시트를 닫고 진행 카드로 돌아간다.
  var onSaved: (() -> Void)?

  /// 선택 장소와 결정 시각, 검증한 일정으로 알림 설정을 구성한다.
  typealias Factory = (Place, Date, ActivityExecution.Schedule) throws -> ActivityDecisionViewModel

  /// 저장소와 시간 및 알림 서비스를 주입할 생성 동작이다.
  private let makeModel: Factory
  /// 전환 준비 직후 비우는 임시 결정이다.
  private var pending: ActivityDecisionViewModel?

  /// 화면에 필요한 서비스 구성 방식을 받는다.
  ///
  /// - Parameter makeModel: 장소와 결정 시각, 확인한 일정으로 설정 상태를 만든다.
  init(makeModel: @escaping Factory) {
    self.makeModel = makeModel
  }

  /// 설정 화면을 열 수 있는지 확인한다.
  ///
  /// - Parameters:
  ///   - place: 선택한 활동의 장소다.
  ///   - date: 결정 버튼을 누른 시각이다.
  ///   - schedule: 출발지를 기준으로 검증한 일정이다.
  /// - Throws: 이전 활동을 읽거나 새 결정을 만들 수 없을 때 발생한다.
  func start(place: Place, at date: Date, schedule: ActivityExecution.Schedule) throws {
    self.pending = try self.makeModel(place, date, schedule)
  }

  /// 세그웨이의 도착 화면에 상태를 전달한다.
  ///
  /// - Parameter screen: 종료 알림 설정 화면이다.
  func prepare(_ screen: ActivityDecisionViewController) {
    screen.onSaved = self.onSaved
    screen.viewModel = self.pending
    self.pending = nil
    screen.sheetPresentationController?.prefersGrabberVisible = true
  }
}
