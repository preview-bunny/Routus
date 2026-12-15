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
  /// 제출한 검색어가 지역 이름인지 확인하는 작업이다.
  private var keywordLookupTask: Task<Void, Never>?
  /// 검색 화면의 뒤로 이동 애니메이션이 끝나기를 기다리는 상태다.
  private var isReturningFromKeywordSearch = false
  /// 메인 지도로 복귀한 뒤 지역 선택 시트에 보여줄 검색 결과다.
  private var pendingRegionQuery: RegionSelectionQuery?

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

  /// 진행 중인 위치 확인과 지역 후보 조회를 취소한다.
  deinit {
    self.locationTask?.cancel()
    self.keywordLookupTask?.cancel()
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
    guard !self.viewModel.isRouteActive,
      !(self.navigationController.topViewController is WalkingDirectionsViewController)
    else { return }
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
    self.cancelKeywordLookup()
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
    self.cancelKeywordLookup()
    self.onShowAIRoute?()
  }

  /// 빈 입력칸으로 열리는 장소 검색 화면에 저장소와 제출·취소 동작을 전달한다.
  ///
  /// - Parameter viewController: 스토리보드에서 생성한 장소 검색 화면이다.
  func preparePlaceSearch(_ viewController: PlaceSearchViewController) {
    self.cancelKeywordLookup()
    viewController.recentSearchStore = self.dependencies.recentSearchStore
    viewController.hidesBottomBarWhenPushed = true
    viewController.onSubmit = { [weak self] keyword in
      self?.submitKeywordSearch(keyword)
    }
    viewController.onBack = { [weak self] in
      self?.navigationController.popViewController(animated: true)
    }
  }

  /// 지역 선택 세그웨이가 열 시트에 검색 서비스, 초기 데이터와 선택 동작을 전달한다.
  ///
  /// - Parameters:
  ///   - viewController: 스토리보드에서 생성한 지역 선택 화면이다.
  ///   - initialQuery: 장소 검색에서 찾은 후보 목록이다. 위치 안내에서 열면 nil이다.
  func prepareRegionSelection(
    _ viewController: RegionSelectionViewController,
    initialQuery: RegionSelectionQuery?
  ) {
    self.cancelKeywordLookup()
    viewController.regionSearchService = self.dependencies.regionSearchService
    viewController.initialQuery = initialQuery
    viewController.onSelect = { [weak self] region in
      self?.navigationController.dismiss(animated: true)
      self?.viewModel.selectRegion(region)
    }
    viewController.onClose = { [weak self] in
      self?.navigationController.dismiss(animated: true)
    }

  }

  /// 선택한 장소를 메인 지도에 정의된 상세 세그웨이로 전달한다.
  ///
  /// - Parameters:
  ///   - place: 목록이나 마커에서 선택한 장소다.
  ///   - mode: 선택한 장소의 검색 모드다. 현재 연결된 상세 화면은 모든 모드에서 공유한다.
  func openPlace(_ place: Place, mode _: PlaceSearchMode) {
    /// 상세 세그웨이를 실행할 메인 지도 화면이다.
    guard let mainMapViewController = self.mainMapViewController,
          self.navigationController.topViewController === mainMapViewController
    else {
      return
    }

    mainMapViewController.showPlaceDetail(for: place)
  }

  /// 탐색 상태를 보관하고 상세 화면에 선택한 장소를 전달한다.
  ///
  /// - Parameters:
  ///   - viewController: 스토리보드에서 생성한 상세 화면이다.
  ///   - place: 목록이나 마커에서 선택한 장소다.
  func preparePlaceDetail(_ viewController: PlaceDetailViewController, place: Place) {
    self.viewModel.prepareForDetailEntry()
    viewController.hidesBottomBarWhenPushed = true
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
  }

  // MARK: - 검색과 길찾기

  /// 지도에 복귀한 뒤 지역 이름이면 지역 선택을, 그 외에는 장소 검색을 진행한다.
  ///
  /// - Parameter keyword: 검색어.
  private func submitKeywordSearch(_ keyword: String) {
    self.cancelKeywordLookup()
    self.isReturningFromKeywordSearch = true
    self.navigationController.popToRootViewController(animated: true)

    /// 검색어와 일치하는 동네·역 후보를 확인할 서비스다.
    let regionSearchService = self.dependencies.regionSearchService
    self.keywordLookupTask = Task { [weak self] in
      /// 지역 검색으로 받은 동네와 역 후보 목록이다.
      let regions = (try? await regionSearchService.searchRegions(matching: keyword)) ?? []
      /// 최신 검색어를 처리 중인 지도 코디네이터다.
      guard let self, !Task.isCancelled else { return }

      self.keywordLookupTask = nil
      /// 주소나 역 이름이 검색어와 일치하는 후보 목록이다.
      let matches = regions.filter { $0.matchesSearchKeyword(keyword) }
      if matches.isEmpty {
        self.viewModel.submitSearch(
          .keyword(center: self.viewModel.searchCenter, keyword: keyword, filters: SearchFilters())
        )
      } else {
        self.pendingRegionQuery = RegionSelectionQuery(keyword: keyword, regions: matches)
        self.showPendingRegionSelection()
      }
    }
  }

  /// 취소하거나 새 검색을 시작할 때 이전 지역 후보 조회와 표시 예약을 지운다.
  private func cancelKeywordLookup() {
    self.keywordLookupTask?.cancel()
    self.keywordLookupTask = nil
    self.pendingRegionQuery = nil
  }

  /// 검색 화면을 닫았고 지도 탭이 보이는 경우에만 지역 선택 시트를 연다.
  private func showPendingRegionSelection() {
    /// 지도에 표시할 지역 후보 목록이다.
    guard !self.isReturningFromKeywordSearch, let query = self.pendingRegionQuery else { return }

    self.pendingRegionQuery = nil
    /// 현재 시트를 표시할 수 있는 메인 지도 화면이다.
    guard let map = self.mainMapViewController,
          self.navigationController.topViewController === map,
          map.viewIfLoaded?.window != nil,
          self.navigationController.presentedViewController == nil
    else {
      return
    }

    /// 지도 화면이 속한 탭 컨트롤러다.
    if
      let tabs = self.navigationController.tabBarController,
      tabs.selectedViewController !== self.navigationController
    {
      return
    }

    map.showRegionSelection(query: query)
  }

  /// 지도 탭 없이 직접 실행한 장소 상세에서도 동일한 도보 안내 지도를 연다.
  ///
  /// - Parameters:
  ///   - editor: 상세에서 세그웨이로 열린 길찾기 화면이다.
  ///   - detail: 주소와 좌표를 전달할 장소 상세 정보다.
  static func prepareStandaloneDirections(
    _ editor: WalkingDirectionsViewController,
    detail: PlaceDetailViewModel
  ) {
    /// 경로 미리보기와 안내 지도에서 함께 사용할 서비스다.
    let dependencies = AppDependencies()
    /// 정확한 좌표가 없으면 길찾기 화면에서 상세 주소를 조회한다.
    let destination = detail.destinationCoordinate.map { detail.destination(at: $0) }
    editor.destinationAddress = detail.place.details?.address
    editor.configure(dependencies: dependencies, destination: destination)
    editor.onStartGuidance = { [weak editor] origin, resolved, route in
      guard let editor, editor.presentedViewController == nil else { return }
      /// 지도 탭에서 쓰는 화면을 독립적인 안내 화면으로 사용한다.
      let storyboard = UIStoryboard(name: "Main", bundle: nil)
      guard let map = storyboard.instantiateViewController(
        withIdentifier: "MainMapViewController"
      ) as? MainMapViewController else {
        assertionFailure("메인 지도 스토리보드 연결을 확인해 주세요.")
        return
      }

      /// 주소로 확인한 좌표에도 상세 화면의 장소 이름을 표시한다.
      let place = detail.destination(at: resolved.coordinate)
      /// 기존 지도 탭이 없는 경우에만 안내용 지도 상태를 만든다.
      let model = MainMapViewModel(
        placeSearchService: dependencies.placeSearchService,
        walkingRouteService: dependencies.walkingRouteService
      )
      model.beginWalkingRoute(origin: origin, destination: place, preview: route)
      map.viewModel = model
      map.mapDisplay = dependencies.makeMapDisplay()
      map.onEndGuidance = { [weak editor] in
        editor?.dismiss(animated: true)
      }
      map.modalPresentationStyle = .fullScreen
      editor.present(map, animated: true)
    }
  }

  /// 선택한 장소를 도착지로 설정하고 길안내 미리보기 화면을 엽니다.
  ///
  /// - Parameter place: 상세 화면에서 선택한 최초 목적지입니다.
  func startWalkingRoute(to place: Place) {
    guard !(self.navigationController.topViewController is WalkingDirectionsViewController) else {
      return
    }

    /// 선택한 장소를 전달할 길안내 스토리보드입니다.
    let storyboard = UIStoryboard(name: "WalkingDirections", bundle: nil)
    /// 출발지와 도착지의 경로를 표시할 화면입니다.
    guard let editor = storyboard.instantiateViewController(
      withIdentifier: "WalkingDirections"
    ) as? WalkingDirectionsViewController else {
      assertionFailure("길안내 화면의 스토리보드 연결을 확인해 주세요.")
      return
    }

    editor.configure(dependencies: self.dependencies, destination: place)
    editor.onStartGuidance = { [weak self, weak editor] origin, destination, route in
      guard let self, let editor, self.navigationController.topViewController === editor else {
        return
      }
      self.locationTask?.cancel()
      self.viewModel.beginWalkingRoute(origin: origin, destination: destination, preview: route)
      self.onShowHome?()
      self.navigationController.popToRootViewController(animated: true)
    }
    self.navigationController.pushViewController(editor, animated: true)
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
        alert.addAction(
          UIAlertAction(title: "설정 열기", style: .default) { _ in
            self.openSettings()
          }
        )
      }
    case .unavailable:
      alert = UIAlertController(
        title: "현재 위치를 확인하지 못했어요",
        message: "잠시 후 다시 시도하거나 지역을 직접 선택해 주세요.",
        preferredStyle: .alert
      )
      alert.addAction(
        UIAlertAction(title: "다시 시도", style: .default) { [weak self] _ in
          self?.refreshCurrentLocation(moveCamera: true, showsErrors: true)
        }
      )
    }
    if offersRegionSelection {
      alert.addAction(
        UIAlertAction(title: "지역 직접 선택", style: .default) { [weak self] _ in
          self?.mainMapViewController?.showRegionSelection()
        }
      )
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
    self.isReturningFromKeywordSearch = false
    self.viewModel.restoreAfterDetail()
    self.showPendingRegionSelection()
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
