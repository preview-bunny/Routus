import CoreLocation
import UIKit

/// 메인 지도 탐색 흐름의 화면 전환과 위치 권한 흐름을 담당한다.
final class MainMapCoordinator: NSObject {
  /// 위치 권한 안내 확인 여부를 저장하는 키를 모아 둔다.
  private enum Constant {
    /// 위치 권한 안내를 이미 보았는지 저장하는 UserDefaults 키.
    static let hasSeenLocationIntroKey = "routus.hasSeenLocationIntro"
  }

  // MARK: Properties

  /// 탭 전환은 `AppCoordinator`가 맡는다.
  var onShowAIRoute: (() -> Void)?
  /// 홈 탭으로 전환을 요청하는 동작.
  var onShowHome: (() -> Void)?

  /// 홈 탭의 내비게이션 컨트롤러.
  private let navigationController: UINavigationController
  /// 앱 전체에서 공유하는 서비스 묶음.
  private let dependencies: AppDependencies
  /// 첫 실행 여부 같은 간단한 값을 저장하는 UserDefaults.
  private let defaults: UserDefaults
  /// 메인 지도의 검색과 길찾기 상태를 관리하는 ViewModel.
  private let viewModel: MainMapViewModel
  /// Coordinator가 연결한 메인 지도 화면.
  private weak var mainMapViewController: MainMapViewController?
  /// 진행 중인 현재 위치 확인 작업.
  private var locationTask: Task<Void, Never>?
  /// 현재 위치를 확인하는 동안 길찾기 버튼을 반복해서 눌러도 한 번만 시작한다.
  private var isStartingRoute = false

  /// 내비게이션 컨트롤러와 서비스 묶음으로 Coordinator와 ViewModel을 만든다.
  ///
  /// - Parameters:
  ///   - navigationController: 화면 전환이 일어난 내비게이션 컨트롤러.
  ///   - dependencies: 앱 전체에서 공유하는 서비스 묶음.
  ///   - defaults: 값을 저장할 UserDefaults.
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

  /// 진행 중인 위치 확인 작업을 취소한다.
  deinit {
    self.locationTask?.cancel()
  }

  // MARK: Start

  /// 메인 지도 화면에 ViewModel과 지도 표시 객체를 연결하고 위치 권한 변경을 구독한다.
  ///
  /// - Parameter viewController: 연결할 메인 지도 화면.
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
      /// 위치 권한 안내를 이미 보았는지 여부.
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

  /// 위치 권한이 바뀌면 현재 위치를 확인하거나 거부 안내를 보여준다.
  ///
  /// - Parameter status: 새 위치 권한 상태.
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

  /// 현재 위치를 확인해 지도에 반영한다.
  ///
  /// - Parameters:
  ///   - moveCamera: 확인한 위치로 지도를 옮길지 여부.
  ///   - showsErrors: 실패했을 때 오류 안내를 보여줄지 여부.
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
        /// 확인한 현재 위치 좌표.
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

  /// AI 루트 탭으로 전환을 요청한다.
  func showAIRoute() {
    self.onShowAIRoute?()
  }

  /// 전체 화면 장소 검색 (S1-2). 탭 바를 숨긴다.
  func showPlaceSearch() {
    guard !(self.navigationController.topViewController is PlaceSearchViewController) else {
      return
    }
    /// 새로 만든 장소 검색 화면.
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
    /// 새로 만든 지역 선택 화면.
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

    /// 새로 만든 장소 상세 화면.
    let viewController: PlaceDetailViewController = self.instantiate(
      storyboard: "PlaceDetail",
      identifier: "PlaceDetail"
    )
    viewController.configure(
      with: PlaceDetailViewModel(
        place: PlaceDetail(place),
        distanceMeters: place.distanceMeters,
        coordinate: (place.coordinate.latitude, place.coordinate.longitude)
      ),
      onStartWalkingRoute: { [weak self] _ in
        self?.startWalkingRoute(to: place)
      }
    )
    self.navigationController.pushViewController(viewController, animated: true)
  }

  // MARK: - 검색과 길찾기

  /// 검색 화면을 닫고 현재 기준점으로 키워드 검색을 시작한다.
  ///
  /// - Parameter keyword: 검색어.
  private func submitKeywordSearch(_ keyword: String) {
    self.navigationController.popToRootViewController(animated: true)
    self.viewModel.submitSearch(
      .keyword(center: self.viewModel.searchCenter, keyword: keyword, filters: SearchFilters())
    )
  }

  /// 현재 위치를 확인한 뒤 지도 탭에서 도보 경로를 시작한다.
  /// 위치를 확인하지 못하면 상세 화면에 남아 안내한다.
  private func startWalkingRoute(to place: Place) {
    guard !self.isStartingRoute else {
      return
    }
    self.isStartingRoute = true
    Task { [weak self] in
      guard let self = self else {
        return
      }
      defer { self.isStartingRoute = false }
      do {
        /// 확인한 현재 위치. 길찾기의 출발지로 쓴다.
        let origin = try await self.dependencies.locationService.currentCoordinate()
        self.viewModel.updateUserCoordinate(origin)
        self.viewModel.beginWalkingRoute(origin: origin, destination: place)
        self.onShowHome?()
        self.navigationController.popToRootViewController(animated: true)
      } catch {
        self.presentLocationProblem(
          error as? LocationError ?? .unavailable,
          offersRegionSelection: false
        )
      }
    }
  }

  // MARK: - 안내

  /// 위치 권한이나 확인 실패를 경고 창으로 알리고 다음 행동을 제안한다.
  ///
  /// - Parameters:
  ///   - error: 알릴 위치 오류.
  ///   - offersRegionSelection: 지역 직접 선택을 선택지로 보여줄지 여부.
  private func presentLocationProblem(
    _ error: LocationError,
    offersRegionSelection: Bool = true
  ) {
    guard let presenter = self.topPresenter() else {
      return
    }
    /// 위치 문제를 알리는 경고 창.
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

  /// 이 앱의 설정 화면을 연다.
  private func openSettings() {
    guard let url = URL(string: UIApplication.openSettingsURLString) else {
      return
    }
    UIApplication.shared.open(url)
  }

  /// 경고 창을 올릴 수 있는 가장 위의 화면을 찾는다.
  /// - Returns: 화면에 올라와 있는 가장 위의 뷰 컨트롤러. 없으면 nil이다.
  private func topPresenter() -> UIViewController? {
    /// 경고 창을 올릴 가장 위의 화면.
    var presenter: UIViewController? = self.navigationController
    while let presented = presenter?.presentedViewController {
      presenter = presented
    }
    return presenter?.view.window == nil ? nil : presenter
  }

  /// 스토리보드에서 지정한 ID의 뷰 컨트롤러를 만든다.
  ///
  /// - Parameters:
  ///   - storyboard: 스토리보드 이름.
  ///   - identifier: 스토리보드에서 지정한 Storyboard ID.
  /// - Returns: 지정한 타입으로 만든 뷰 컨트롤러.
  private func instantiate<T: UIViewController>(storyboard: String, identifier: String) -> T {
    /// 화면을 불러올 스토리보드.
    let storyboard = UIStoryboard(name: storyboard, bundle: nil)
    /// 스토리보드에서 만든 뷰 컨트롤러.
    let instance = storyboard.instantiateViewController(withIdentifier: identifier)
    guard let viewController = instance as? T else {
      fatalError("\(identifier)를 \(T.self)로 만들 수 없어요. 스토리보드의 Custom Class를 확인해 주세요.")
    }
    return viewController
  }
}

// MARK: - UINavigationControllerDelegate

/// 상세 화면에서 지도로 돌아올 때 탐색 상태를 복원한다.
extension MainMapCoordinator: UINavigationControllerDelegate {
  /// 지도 화면이 다시 보이면 상세 진입 전의 탐색 상태를 복원한다.
  ///
  /// - Parameters:
  ///   - navigationController: 화면 전환이 일어난 내비게이션 컨트롤러.
  ///   - viewController: 새로 보이게 된 뷰 컨트롤러.
  ///   - animated: 애니메이션을 적용할지 여부.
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

/// 내비게이션 바를 숨겨도 화면 가장자리 스와이프로 뒤로 가게 한다.
extension MainMapCoordinator: UIGestureRecognizerDelegate {
  /// 화면이 두 개 이상 쌓여 있을 때만 스와이프 뒤로 가기를 허용한다.
  ///
  /// - Parameter gestureRecognizer: 시작하려는 제스처 인식기.
  /// - Returns: 스와이프 뒤로 가기를 시작해도 되면 true.
  func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
    return self.navigationController.viewControllers.count > 1
  }
}
