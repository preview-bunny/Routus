import UIKit

/// 상세 화면에서 위치 확인 중인 버튼과 요청을 관리한다.
protocol WalkingOriginPresenting: UIViewController {
  /// 상세 화면의 스토리보드에 연결된 길찾기 전환 식별자다.
  var walkingSegueID: String { get }
  /// 현재 화면에서만 유효한 출발지 요청이다.
  var originRequest: WalkingOriginRequest { get }
  /// 앱과 공유하는 위치 서비스다. 단독 실행 시 기기 서비스를 사용한다.
  var originService: LocationService? { get set }
  /// 위치 확인 중 진행 상태를 보여줄 버튼이다.
  var originButton: UIButton { get }
}

/// 두 상세 화면에서 같은 권한 안내와 재시도 동작을 사용한다.
extension WalkingOriginPresenting {
  /// 현재 상세가 표시 중이고 출발지가 확인된 경우에만 전환을 진행한다.
  ///
  /// - Parameter open: 확인한 현재 위치로 길찾기를 열 동작이다.
  func confirmWalkingOrigin(_ open: @escaping (Coordinate) -> Void) {
    guard !self.originRequest.isChecking, self.viewIfLoaded?.window != nil else { return }
    self.originButton.configuration?.showsActivityIndicator = true
    self.originButton.isEnabled = false
    self.originRequest.start(using: self.originService ?? CoreLocationService()) {
      [weak self] result in
      guard let self else { return }
      self.restoreOriginButton()
      guard self.viewIfLoaded?.window != nil, self.presentedViewController == nil,
        !self.isBeingDismissed, !self.isMovingFromParent else { return }
      if let navigation = self.navigationController, navigation.topViewController !== self {
        return
      }
      switch result {
      case let .success(origin):
        open(origin)
      case let .failure(error):
        MainMapCoordinator.showWalkingLocationProblem(error, from: self) { [weak self] in
          self?.confirmWalkingOrigin(open)
        }
      }
    }
  }

  /// 화면 이탈 시 지연된 위치 응답을 무시하고 버튼을 복원한다.
  func cancelWalkingOrigin() {
    guard self.originRequest.isChecking else { return }
    self.originRequest.cancel()
    self.restoreOriginButton()
  }

  /// 위치 확인이 끝난 버튼을 다시 사용할 수 있게 한다.
  private func restoreOriginButton() {
    self.originButton.configuration?.showsActivityIndicator = false
    self.originButton.isEnabled = true
  }
}
