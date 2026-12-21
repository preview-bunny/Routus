import CoreLocation
import UIKit

/// 상세 화면에서 위치 확인 중인 버튼과 요청을 관리한다.
protocol WalkingOriginPresenting: UIViewController {
  /// 상세 화면의 스토리보드에 연결된 길찾기 전환 식별자다.
  var walkingSegueID: String { get }
  /// 지도 탭의 길찾기 서비스 구성을 제공하는 객체다.
  var walkingCoordinator: MainMapCoordinator? { get }
  /// 길찾기를 누르면 넘겨줄 지도 엔진이다.
  var preparedWalkingMap: MapDisplaying? { get set }
  /// 현재 화면에서만 유효한 출발지 요청이다.
  var originRequest: WalkingOriginRequest { get }
  /// 앱과 공유하는 위치 서비스다. 단독 실행 시 기기 서비스를 사용한다.
  var originService: LocationService? { get set }
  /// 위치 확인 중 진행 상태를 보여줄 버튼이다.
  var originButton: UIButton { get }
}

/// 두 상세 화면에서 같은 권한 안내와 재시도 동작을 사용한다.
extension WalkingOriginPresenting {
  /// 상세와 길찾기 버튼이 같은 위치 요청과 최근 좌표를 공유하도록 준비한다.
  func prepareWalkingOrigin() {
    /// 단독 상세에서도 버튼을 누를 때까지 유지할 위치 서비스다.
    let service = self.originService ?? CoreLocationService()
    self.originService = service
    self.originRequest.prepare(using: service)
  }

  /// 상세가 열린 뒤 위치 접근이 허용된 기기에서 길찾기 지도 엔진만 준비한다.
  func prepareWalkingMap() {
    guard
      self.preparedWalkingMap == nil,
      let status = (self.originService as? LocationAuthorizing)?.authorizationStatus,
      status == .authorizedAlways || status == .authorizedWhenInUse
    else {
      return
    }

    /// 실제 길찾기에 사용할 동일한 지도다.
    let map = self.walkingCoordinator?.makeWalkingMap() ?? AppDependencies.makeDefaultMapDisplay()
    self.preparedWalkingMap = map
    map.prepareEngine()
  }

  /// 상세에서 준비한 지도를 길찾기 화면에 한 번만 전달한다.
  ///
  /// - Returns: 준비한 지도 또는 사전 준비를 하지 않았을 때 nil이다.
  func takeWalkingMap() -> MapDisplaying? {
    defer { self.preparedWalkingMap = nil }
    return self.preparedWalkingMap
  }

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
      guard
        self.viewIfLoaded?.window != nil,
        self.presentedViewController == nil,
        !self.isBeingDismissed,
        !self.isMovingFromParent
      else {
        return
      }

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
    if self.originRequest.isChecking {
      self.restoreOriginButton()
    }
    self.originRequest.cancel()
  }

  /// 위치 확인이 끝난 버튼을 다시 사용할 수 있게 한다.
  private func restoreOriginButton() {
    self.originButton.configuration?.showsActivityIndicator = false
    self.originButton.isEnabled = true
  }
}
