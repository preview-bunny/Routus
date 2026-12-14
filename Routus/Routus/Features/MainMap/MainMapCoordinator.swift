import CoreLocation
import UIKit

/// 메인 지도 탐색 흐름의 화면 전환과 위치 권한 흐름을 담당한다.
final class MainMapCoordinator: NSObject {
  private enum Constant {
    static let hasSeenLocationIntroKey = "routus.hasSeenLocationIntro"
  }

  // MARK: Properties

  /// 탭 전환은 `AppCoordinator`가 맡는다.
  var onShowAIRoute: (() -> Void)?
  var onShowHome: (() -> Void)?

  private let navigationController: UINavigationController
  private let dependencies: AppDependencies
  private let defaults: UserDefaults
  private let viewModel: MainMapViewModel
  private weak var mainMapViewController: MainMapViewController?
  private var locationTask: Task<Void, Never>?

  init(
    navigationController: UINavigationController,
    dependencies: AppDependencies,
    defaults: UserDefaults = .standard
  ) {
    self.navigationController = navigationController
    self.dependencies = dependencies
    self.defaults = defaults
    self.viewModel = MainMapViewModel(
      placeSearchService: dependencies.placeSearchService,
      walkingRouteService: dependencies.walkingRouteService
    )
    super.init()
  }

  deinit {
    self.locationTask?.cancel()
  }

  // MARK: Start

  func start(with viewController: MainMapViewController) {
    self.mainMapViewController = viewController
    viewController.viewModel = self.viewModel
    viewController.coordinator = self
    viewController.mapDisplay = self.dependencies.makeMapDisplay()

    self.navigationController.delegate = self
    self.navigationController.setNavigationBarHidden(true, animated: false)
    // 내비게이션 바를 숨겨도 화면 가장자리 스와이프로 뒤로 갈 수 있게 한다.
    self.navigationController.interactivePopGestureRecognizer?.delegate = self

    self.dependencies.locationService.onAuthorizationChange = { [weak self] status in
      self?.locationAuthorizationDidChange(to: status)
    }
  }

  // MARK: - 첫 실행 위치 권한 (S1-1)

  /// 지도가 처음 표시될 때 호출한다. 권한이 이미 있으면 현재 위치로 지도를 맞춘다.
  func mapDidAppearFirstTime() {
    switch self.dependencies.locationService.authorizationStatus {
    case .notDetermined:
      let hasSeenIntro = self.defaults.bool(forKey: Constant.hasSeenLocationIntroKey)
      if !hasSeenIntro {
        self.mainMapViewController?.setLocationIntroVisible(true)
      }
    case .authorizedWhenInUse, .authorizedAlways:
      self.refreshCurrentLocation(moveCamera: true, showsErrors: false)
    case .denied, .restricted:
      break
    @unknown default:
      break
    }
  }

  /// `허용하기`: 시스템 권한 팝업을 요청한다.
  func allowLocationFromIntro() {
    self.defaults.set(true, forKey: Constant.hasSeenLocationIntroKey)
    self.mainMapViewController?.setLocationIntroVisible(false)
    self.dependencies.locationService.requestWhenInUseAuthorizationIfNeeded()
  }

  /// `나중에 하기`: 안내를 닫고 지도 탐색을 계속한다.
  func dismissLocationIntro() {
    self.defaults.set(true, forKey: Constant.hasSeenLocationIntroKey)
    self.mainMapViewController?.setLocationIntroVisible(false)
  }

  private func locationAuthorizationDidChange(to status: CLAuthorizationStatus) {
    switch status {
    case .authorizedWhenInUse, .authorizedAlways:
      self.refreshCurrentLocation(moveCamera: true, showsErrors: false)
    case .denied, .restricted:
      // 처음 요청에서 거부한 경우에도 지도 탐색은 계속할 수 있다.
      guard self.defaults.bool(forKey: Constant.hasSeenLocationIntroKey) else {
        return
      }
      self.presentLocationProblem(.denied)
    case .notDetermined:
      break
    @unknown default:
      break
    }
  }

  // MARK: - 현재 위치

  /// 현재 위치 버튼. 지도를 현재 위치로 이동한다.
  func moveToCurrentLocation() {
    self.refreshCurrentLocation(moveCamera: true, showsErrors: true)
  }

  /// `가까운 곳`. 현재 위치만 검색 기능에 전달한다.
  func searchNearby() {
    self.requestCurrentCoordinate(showsErrors: true) { [weak self] coordinate in
      self?.viewModel.searchNearby(from: coordinate)
    }
  }

  private func refreshCurrentLocation(moveCamera: Bool, showsErrors: Bool) {
    self.requestCurrentCoordinate(showsErrors: showsErrors) { [weak self] coordinate in
      guard let self = self else {
        return
      }
      self.viewModel.updateUserCoordinate(coordinate)
      if moveCamera {
        self.viewModel.moveCamera(to: coordinate, zoomLevel: MapCamera.defaultZoomLevel)
      }
    }
  }

  /// 같은 요청이 겹치면 이전 요청은 취소하고 마지막 요청만 처리한다.
  private func requestCurrentCoordinate(
    showsErrors: Bool,
    onSuccess: @escaping (Coordinate) -> Void
  ) {
    self.locationTask?.cancel()
    self.locationTask = Task { [weak self] in
      guard let self = self else {
        return
      }
      do {
        let coordinate = try await self.dependencies.locationService.currentCoordinate()
        guard !Task.isCancelled else {
          return
        }
        onSuccess(coordinate)
      } catch is CancellationError {
        return
      } catch {
        guard showsErrors else {
          return
        }
        self.presentLocationProblem(error as? LocationError ?? .unavailable)
      }
    }
  }

  // MARK: - 화면 전환

  func showAIRoute() {
    self.onShowAIRoute?()
  }

  /// 전체 화면 장소 검색 (S1-2). 탭 바를 숨긴다.
  func showPlaceSearch() {
    guard !(self.navigationController.topViewController is PlaceSearchViewController) else {
      return
    }
    let viewController: PlaceSearchViewController = self.instantiate(
      storyboard: "PlaceSearch",
      identifier: "PlaceSearchViewController"
    )
    viewController.recentSearchStore = self.dependencies.recentSearchStore
    viewController.hidesBottomBarWhenPushed = true
    viewController.onSubmit = { [weak self] keyword in
      self?.submitKeywordSearch(keyword)
    }
    viewController.onBack = { [weak self] in
      self?.navigationController.popViewController(animated: true)
    }
    self.navigationController.pushViewController(viewController, animated: true)
  }

  /// 지역 선택 하단 시트 (S1-5). 중간 높이에서 시작한다.
  func showRegionSelection() {
    guard self.navigationController.presentedViewController == nil else {
      return
    }
    let viewController: RegionSelectionViewController = self.instantiate(
      storyboard: "RegionSelection",
      identifier: "RegionSelectionViewController"
    )
    viewController.regionSearchService = self.dependencies.regionSearchService
    viewController.onSelect = { [weak self] region in
      self?.navigationController.dismiss(animated: true)
      self?.viewModel.selectRegion(region)
    }
    viewController.onClose = { [weak self] in
      self?.navigationController.dismiss(animated: true)
    }

    viewController.modalPresentationStyle = .pageSheet
    if let sheet = viewController.sheetPresentationController {
      sheet.detents = [.medium(), .large()]
      sheet.selectedDetentIdentifier = .medium
      sheet.prefersGrabberVisible = true
    }
    self.navigationController.present(viewController, animated: true)
  }

  /// 장소 상세 (S1-4). 진입 직전의 탐색 상태를 보관한 뒤 탭 바를 숨기고 연다.
  func showPlaceDetail(_ place: Place) {
    guard !(self.navigationController.topViewController is PlaceDetailViewController) else {
      return
    }
    self.viewModel.prepareForDetailEntry()

    let viewController: PlaceDetailViewController = self.instantiate(
      storyboard: "PlaceDetail",
      identifier: "PlaceDetailViewController"
    )
    viewController.place = place
    viewController.staticMapService = self.dependencies.staticMapService
    viewController.hidesBottomBarWhenPushed = true
    viewController.onBack = { [weak self] in
      self?.navigationController.popViewController(animated: true)
    }
    viewController.onRouteRequested = { [weak self, weak viewController] in
      guard let self = self, let viewController = viewController else {
        return
      }
      self.startWalkingRoute(to: place, from: viewController)
    }
    self.navigationController.pushViewController(viewController, animated: true)
  }

  // MARK: - 검색과 길찾기

  private func submitKeywordSearch(_ keyword: String) {
    self.navigationController.popToRootViewController(animated: true)
    self.viewModel.submitSearch(
      .keyword(center: self.viewModel.searchCenter, keyword: keyword, filters: SearchFilters())
    )
  }

  /// 현재 위치를 확인한 뒤 지도 탭에서 도보 경로를 시작한다.
  /// 위치를 확인하지 못하면 상세 화면에 남아 안내한다.
  private func startWalkingRoute(to place: Place, from detail: PlaceDetailViewController) {
    detail.setRouteRequesting(true)
    Task { [weak self, weak detail] in
      guard let self = self else {
        return
      }
      do {
        let origin = try await self.dependencies.locationService.currentCoordinate()
        detail?.setRouteRequesting(false)
        self.viewModel.updateUserCoordinate(origin)
        self.viewModel.beginWalkingRoute(origin: origin, destination: place)
        self.onShowHome?()
        self.navigationController.popToRootViewController(animated: true)
      } catch {
        detail?.setRouteRequesting(false)
        self.presentLocationProblem(
          error as? LocationError ?? .unavailable,
          offersRegionSelection: false
        )
      }
    }
  }

  // MARK: - 안내

  private func presentLocationProblem(
    _ error: LocationError,
    offersRegionSelection: Bool = true
  ) {
    guard let presenter = self.topPresenter() else {
      return
    }
    let alert: UIAlertController
    switch error {
    case .denied, .restricted:
      alert = UIAlertController(
        title: "위치 접근이 꺼져 있어요",
        message: "설정에서 위치 접근을 허용하면 현재 위치를 사용할 수 있어요.",
        preferredStyle: .alert
      )
      if error == .denied {
        alert.addAction(UIAlertAction(title: "설정 열기", style: .default) { _ in
          self.openSettings()
        })
      }
    case .unavailable:
      alert = UIAlertController(
        title: "현재 위치를 확인하지 못했어요",
        message: "잠시 후 다시 시도하거나 지역을 직접 선택해 주세요.",
        preferredStyle: .alert
      )
      alert.addAction(UIAlertAction(title: "다시 시도", style: .default) { [weak self] _ in
        self?.refreshCurrentLocation(moveCamera: true, showsErrors: true)
      })
    }
    if offersRegionSelection {
      alert.addAction(UIAlertAction(title: "지역 직접 선택", style: .default) { [weak self] _ in
        self?.showRegionSelection()
      })
    }
    alert.addAction(UIAlertAction(title: "닫기", style: .cancel))
    presenter.present(alert, animated: true)
  }

  private func openSettings() {
    guard let url = URL(string: UIApplication.openSettingsURLString) else {
      return
    }
    UIApplication.shared.open(url)
  }

  private func topPresenter() -> UIViewController? {
    var presenter: UIViewController? = self.navigationController
    while let presented = presenter?.presentedViewController {
      presenter = presented
    }
    return presenter?.view.window == nil ? nil : presenter
  }

  private func instantiate<T: UIViewController>(storyboard: String, identifier: String) -> T {
    let storyboard = UIStoryboard(name: storyboard, bundle: nil)
    let instance = storyboard.instantiateViewController(withIdentifier: identifier)
    guard let viewController = instance as? T else {
      fatalError("\(identifier)를 \(T.self)로 만들 수 없어요. 스토리보드의 Custom Class를 확인해 주세요.")
    }
    return viewController
  }
}

// MARK: - UINavigationControllerDelegate

extension MainMapCoordinator: UINavigationControllerDelegate {
  func navigationController(
    _ navigationController: UINavigationController,
    didShow viewController: UIViewController,
    animated: Bool
  ) {
    // 상세·검색에서 지도로 돌아오면 진입 직전의 지도 상태를 복원한다.
    guard viewController === self.mainMapViewController else {
      return
    }
    self.viewModel.restoreAfterDetail()
  }
}

// MARK: - UIGestureRecognizerDelegate

extension MainMapCoordinator: UIGestureRecognizerDelegate {
  func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
    return self.navigationController.viewControllers.count > 1
  }
}
