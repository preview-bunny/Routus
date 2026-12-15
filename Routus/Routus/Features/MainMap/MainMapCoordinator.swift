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
  /// 검색 입력 화면을 닫은 뒤 처리할 장소 검색 요청이다.
  private var searchAfterReturn: PlaceSearchRequest?
  /// 위치를 확인할 수 없을 때 지역 선택으로 이어갈 검색 입력이다.
  private var pendingSearch: PlaceSearchRequest?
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
    /// 상세에서 요청한 권한 결과는 해당 화면이 직접 처리한다.
    let selected = self.navigationController.tabBarController?.selectedViewController
    /// 즐겨찾기에서 진입한 상세도 현재 탭을 기준으로 확인한다.
    let active = (selected as? UINavigationController) ?? self.navigationController
    guard !(active.topViewController is WalkingOriginPresenting),
      self.locationTask == nil, !self.viewModel.isRouteActive,
      !(active.topViewController is WalkingDirectionsViewController)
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
    self.pendingSearch = nil
    self.requestCurrentCoordinate(showsErrors: true, retry: { [weak self] in
      self?.searchNearby()
    }) { [weak self] coordinate in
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
  ///
  /// - Parameters:
  ///   - showsErrors: 위치 실패 시 경고를 표시할지 여부.
  ///   - retry: 실패 안내에서 사용자가 다시 시도할 동작.
  ///   - onSuccess: 현재 위치를 확인한 후 호출할 동작.
  private func requestCurrentCoordinate(
    showsErrors: Bool,
    retry: (() -> Void)? = nil,
    onSuccess: @escaping (Coordinate) -> Void
  ) {
    self.locationTask?.cancel()
    self.locationTask = Task { [weak self] in
      guard let self = self else {
        return
      }
      defer {
        if !Task.isCancelled {
          self.locationTask = nil
        }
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
        guard showsErrors, !Task.isCancelled else { return }
        self.presentLocationProblem(error as? LocationError ?? .unavailable, retry: retry)
      }
    }
  }

  // MARK: - 화면 전환

  /// 빈 입력칸으로 열리는 장소 검색 화면에 저장소와 제출·취소 동작을 전달한다.
  ///
  /// - Parameter viewController: 스토리보드에서 생성한 장소 검색 화면.
  func preparePlaceSearch(_ viewController: PlaceSearchViewController) {
    self.cancelKeywordLookup()
    self.locationTask?.cancel()
    self.locationTask = nil
    self.pendingSearch = nil
    viewController.recentSearchStore = self.dependencies.recentSearchStore
    viewController.initialKeyword = self.viewModel.lastRequest?.keyword
    viewController.hidesBottomBarWhenPushed = true
    viewController.onSubmit = { [weak self] keyword in
      self?.submitKeywordSearch(keyword)
    }
    viewController.onBack = { [weak self] in
      self?.navigationController.popViewController(animated: true)
    }
  }

  /// 적용했던 추천 조건과 해당 화면의 제출 동작을 연결한다.
  ///
  /// - Parameter viewController: 버튼의 세그웨이가 여는 추천 조건 화면.
  func prepareRecommendationConditions(_ viewController: QuickSearchConditionsViewController) {
    self.cancelKeywordLookup()
    self.locationTask?.cancel()
    self.locationTask = nil
    self.pendingSearch = nil
    viewController.viewModel = QuickSearchConditionsViewModel(
      criteria: self.viewModel.recommendationCriteria
    )
    viewController.hidesBottomBarWhenPushed = true
    viewController.onSubmit = { [weak self] criteria in
      guard let self else { return }
      self.viewModel.recommendationCriteria = criteria
      self.searchAfterReturn = .conditions(
        center: self.viewModel.searchCenter,
        keyword: nil,
        filters: criteria.filters
      )
      self.navigationController.popToRootViewController(animated: true)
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
    self.locationTask?.cancel()
    self.locationTask = nil
    viewController.modalPresentationStyle = .pageSheet
    viewController.sheetPresentationController?.detents = [.medium(), .large()]
    viewController.sheetPresentationController?.selectedDetentIdentifier = .medium
    viewController.sheetPresentationController?.prefersGrabberVisible = true
    viewController.regionSearchService = self.dependencies.regionSearchService
    viewController.initialQuery = initialQuery
    /// 위치를 확인하지 못해 이 시트에서 기준 지역을 선택해야 하는 요청이다.
    let request = self.pendingSearch
    self.pendingSearch = nil
    viewController.onSelect = { [weak self, weak viewController] region in
      guard let viewController, !viewController.isBeingDismissed else { return }
      viewController.dismiss(animated: true) { [weak self] in
        self?.viewModel.selectRegion(region, pendingRequest: request)
      }
    }
    viewController.onClose = { [weak viewController] in
      viewController?.dismiss(animated: true)
    }
  }

  /// 선택한 장소와 검색 모드에 맞는 상세 화면을 연다.
  ///
  /// - Parameters:
  ///   - place: 지도 결과나 즐겨찾기에서 선택한 장소다.
  ///   - mode: 장소가 나온 검색 모드다. 즐겨찾기는 일반 상세를 여는 `.keyword`를 사용한다.
  func openPlace(_ place: Place, mode: PlaceSearchMode) {
    /// 현재 탭에서 장소 상세를 열 내비게이션이다.
    let activeNavigation = self.navigationController.tabBarController?.selectedViewController
      as? UINavigationController ?? self.navigationController
    if activeNavigation !== self.navigationController {
      guard mode == .keyword,
            let favorites = activeNavigation.topViewController as? FavoritesViewController else {
        return
      }
      favorites.showPlaceDetail(for: place)
      return
    }

    /// 상세 세그웨이를 실행할 메인 지도 화면이다.
    guard let mainMapViewController = self.mainMapViewController,
          self.navigationController.topViewController === mainMapViewController
    else {
      return
    }

    if mode == .conditions {
      mainMapViewController.showRecommendationDetail(for: place)
    } else {
      mainMapViewController.showPlaceDetail(for: place)
    }
  }

  /// 탐색 상태를 보관하고 일반 상세에 장소와 저장 동작을 전달한다.
  ///
  /// - Parameters:
  ///   - viewController: 스토리보드에서 생성한 상세 화면이다.
  ///   - place: 목록이나 마커에서 선택한 장소다.
  func preparePlaceDetail(_ viewController: PlaceDetailViewController, place: Place) {
    self.viewModel.prepareForDetailEntry()
    self.configurePlaceDetail(viewController, place: place)
  }

  /// 지도와 즐겨찾기에서 여는 공통 장소 상세에 저장·길찾기 동작을 연결한다.
  ///
  /// - Parameters:
  ///   - viewController: 선택한 장소를 표시할 공통 상세 화면.
  ///   - place: 사용자가 선택한 장소.
  func configurePlaceDetail(_ viewController: PlaceDetailViewController, place: Place) {
    /// 여러 화면에서 쓰는 즐겨찾기 저장소다.
    let store = self.dependencies.favoritesStore
    /// 일반 상세의 장소가 기존 즐겨찾기에 포함되어 있는지 나타낸다.
    let isFavorite = (try? store.isFavorite(place)) ?? false
    viewController.hidesBottomBarWhenPushed = true
    viewController.originService = self.dependencies.locationService
    viewController.configure(
      with: place,
      isFavorite: isFavorite,
      onToggleFavorite: { try store.toggleFavorite($0) },
      onStartWalkingRoute: { [weak self, weak viewController] place in
        self?.startWalkingRoute(to: place, in: viewController?.navigationController)
      }
    )
  }

  /// 추천 상세에 장소, 추천 활동과 지도 복귀 동작을 연결한다.
  ///
  /// - Parameters:
  ///   - viewController: 스토리보드에서 생성한 추천 상세 화면.
  ///   - place: 선택한 추천 장소.
  func prepareRecommendationDetail(
    _ viewController: RecommendationDetailViewController,
    place: Place
  ) {
    self.viewModel.prepareForDetailEntry()
    viewController.hidesBottomBarWhenPushed = true
    viewController.viewModel = RecommendationDetailViewModel(
      place: place,
      store: self.dependencies.favoritesStore
    )
    viewController.originService = self.dependencies.locationService
    viewController.onPrepareWalkingDirections = {
      [weak self, weak viewController] directions, place in
      self?.configureWalkingDirections(
        directions,
        destination: place,
        from: viewController?.navigationController
      )
    }
  }

  /// 메인 지도에 표시할 즐겨찾기 상태를 읽는다.
  ///
  /// - Returns: 즐겨찾기에 저장한 장소와 추천 활동.
  /// - Throws: 저장소를 읽지 못하면 발생한다.
  func loadFavorites() throws -> [FavoritePlace] {
    try self.dependencies.favoritesStore.loadFavorites()
  }

  /// 추천 결과에서 즐겨찾기 상태를 전환한다.
  ///
  /// - Parameter place: 저장하거나 취소할 추천 장소.
  /// - Returns: 동작 이후 장소가 즐겨찾기에 남아 있으면 참.
  /// - Throws: 저장소를 읽거나 갱신하지 못하면 발생한다.
  func toggleFavorite(_ place: Place) throws -> Bool {
    try self.dependencies.favoritesStore.toggleFavorite(place)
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
        self.searchAfterReturn = .keyword(
          center: self.viewModel.searchCenter,
          keyword: keyword,
          filters: SearchFilters()
        )
        self.submitPendingMapSearch()
      } else {
        self.pendingRegionQuery = RegionSelectionQuery(keyword: keyword, regions: matches)
        self.showPendingRegionSelection()
      }
    }
  }

  /// 사용자가 고른 지역이나 확인한 현재 위치를 기준으로 검색 요청을 보낸다.
  ///
  /// - Parameter request: 적용한 검색어와 필터를 보관한 요청.
  private func submitAtBrowsingCenter(_ request: PlaceSearchRequest) {
    if self.viewModel.region != nil || self.viewModel.userCoordinate != nil {
      self.pendingSearch = nil
      self.viewModel.submitSearch(request.moving(to: self.viewModel.searchCenter))
      return
    }

    self.pendingSearch = request
    self.requestCurrentCoordinate(showsErrors: true, retry: { [weak self] in
      self?.submitAtBrowsingCenter(request)
    }) { [weak self] coordinate in
      guard let self else { return }
      self.pendingSearch = nil
      self.viewModel.updateUserCoordinate(coordinate)
      self.viewModel.moveCamera(to: coordinate)
      self.viewModel.submitSearch(request.moving(to: coordinate))
    }
  }

  /// 지도 화면의 전환이 완료돼 검색 실패나 위치 권한을 안내할 수 있을 때 요청을 보낸다.
  private func submitPendingMapSearch() {
    guard !self.isReturningFromKeywordSearch,
          let request = self.searchAfterReturn else { return }
    self.searchAfterReturn = nil
    self.submitAtBrowsingCenter(request)
  }

  /// 취소하거나 새 검색을 시작할 때 이전 지역 후보 조회와 표시 예약을 지운다.
  private func cancelKeywordLookup() {
    self.keywordLookupTask?.cancel()
    self.keywordLookupTask = nil
    self.pendingRegionQuery = nil
    self.searchAfterReturn = nil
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

  /// 길찾기 화면 너비에 맞춰 경로 상세 시트를 열고 안내 시작 동작을 연결한다.
  ///
  /// - Parameters:
  ///   - details: 지도에 표시된 도보 경로의 요약과 구간 정보다.
  ///   - presenter: 시트 아래에 유지할 길찾기 화면이다.
  ///   - onStart: 현재 위치를 다시 확인하고 안내를 시작할 동작이다.
  static func presentRouteDetails(
    _ details: WalkingRouteDetails,
    from presenter: WalkingDirectionsViewController,
    onStart: (() -> Void)?
  ) {
    /// 길찾기와 같은 스토리보드에서 불러온 상세 화면이다.
    guard let sheet = presenter.storyboard?.instantiateViewController(
      withIdentifier: "WalkingRouteDetails"
    ) as? WalkingRouteDetailsViewController else {
      assertionFailure("경로 상세 스토리보드 연결을 확인해 주세요.")
      return
    }
    sheet.details = details
    sheet.onStart = onStart
    sheet.modalPresentationStyle = .custom
    sheet.transitioningDelegate = sheet
    presenter.present(sheet, animated: true)
  }

  /// 지도 탭 없이 실행한 장소 상세에서도 안내 시작 시 전체 화면 지도를 즉시 표시한다.
  ///
  /// - Parameters:
  ///   - editor: 상세에서 세그웨이로 열린 길찾기 화면이다.
  ///   - detail: 주소와 좌표를 전달할 장소 상세 정보다.
  static func prepareStandaloneDirections(
    _ editor: WalkingDirectionsViewController,
    detail: PlaceDetailViewModel
  ) {
    /// 길찾기와 안내 지도에서 함께 사용할 서비스다.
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
      editor.present(map, animated: false)
    }
  }

  /// 선택한 장소를 도착지로 설정하고 길찾기 화면을 엽니다.
  ///
  /// - Parameter place: 상세 화면에서 선택한 최초 목적지입니다.
  func startWalkingRoute(to place: Place) {
    self.startWalkingRoute(to: place, in: nil)
  }

  /// 기존 길안내 화면을 장소 상세와 같은 내비게이션에서 엽니다.
  ///
  /// - Parameters:
  ///   - place: 상세 화면에서 선택한 최초 목적지입니다.
  ///   - navigation: 출발 탭의 내비게이션이며 생략하면 홈 탭을 사용합니다.
  private func startWalkingRoute(to place: Place, in navigation: UINavigationController?) {
    /// 길안내에서 뒤로 갈 때 원래 상세로 돌아가기 위한 내비게이션입니다.
    let navigation = navigation ?? self.navigationController
    guard let detail = navigation.topViewController as? WalkingOriginPresenting else { return }
    detail.confirmWalkingOrigin { [weak self, weak navigation] origin in
      guard let self, let navigation else { return }
      self.openWalkingDirections(to: place, origin: origin, in: navigation)
    }
  }

  /// 위치 확인을 마친 상세에서 길찾기 화면을 연다.
  ///
  /// - Parameters:
  ///   - place: 상세에서 선택한 목적지다.
  ///   - origin: 상세에서 확보한 현재 위치다.
  ///   - navigation: 상세가 표시된 탭의 내비게이션이다.
  private func openWalkingDirections(
    to place: Place,
    origin: Coordinate,
    in navigation: UINavigationController
  ) {
    /// 선택한 장소를 전달할 길안내 스토리보드입니다.
    let storyboard = UIStoryboard(name: "WalkingDirections", bundle: nil)
    /// 출발지와 도착지의 경로를 표시할 화면이다.
    guard let editor = storyboard.instantiateViewController(
      withIdentifier: "WalkingDirections"
    ) as? WalkingDirectionsViewController else {
      assertionFailure("길안내 화면의 스토리보드 연결을 확인해 주세요.")
      return
    }

    editor.initialOrigin = origin
    self.configureWalkingDirections(editor, destination: place, from: navigation)
    navigation.pushViewController(editor, animated: true)
  }

  /// 길안내 화면을 준비하고 안내 시작 시 전환 애니메이션 없이 지도 탭을 표시한다.
  ///
  /// - Parameters:
  ///   - viewController: 안내 시작 동작을 연결할 길찾기 화면이다.
  ///   - destination: 상세에서 선택한 도착 장소다.
  ///   - source: 상세를 열었던 탭의 내비게이션. 생략하면 홈 탭을 사용한다.
  private func configureWalkingDirections(
    _ viewController: WalkingDirectionsViewController,
    destination: Place,
    from source: UINavigationController?
  ) {
    /// 길안내를 열었던 탭의 내비게이션이다.
    let navigation = source ?? self.navigationController
    viewController.configure(dependencies: self.dependencies, destination: destination)
    viewController.onStartGuidance = { [weak self, weak navigation, weak viewController]
      origin, destination, route in
      guard let self, let navigation, let viewController,
        navigation.topViewController === viewController else {
        return
      }
      self.locationTask?.cancel()
      self.locationTask = nil
      UIView.performWithoutAnimation {
        if navigation !== self.navigationController {
          self.viewModel.prepareForDetailEntry()
          navigation.popToRootViewController(animated: false)
        }
        self.viewModel.beginWalkingRoute(origin: origin, destination: destination, preview: route)
        self.navigationController.popToRootViewController(animated: false)
        self.onShowHome?()
        self.navigationController.view.layoutIfNeeded()
      }
    }
  }

  // MARK: - 안내

  /// 위치 권한이나 확인 실패를 경고 창으로 알리고 다음 행동을 제안한다.
  ///
  /// - Parameters:
  ///   - error: 알릴 위치 오류.
  ///   - retry: 위치 확인을 다시 시도할 동작.
  private func presentLocationProblem(_ error: LocationError, retry: (() -> Void)? = nil) {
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
      alert.addAction(UIAlertAction(title: "다시 시도", style: .default) { [weak self] _ in
        if let retry {
          retry()
        } else {
          self?.refreshCurrentLocation(moveCamera: true, showsErrors: true)
        }
      })
    }
    alert.addAction(UIAlertAction(title: "지역 직접 선택", style: .default) { [weak self] _ in
      self?.mainMapViewController?.showRegionSelection()
    })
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
    self.submitPendingMapSearch()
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

/// 상세와 길찾기에서 위치 확인에 실패한 이유에 맞는 행동을 안내한다.
extension MainMapCoordinator {
  /// 권한 거부 시 앱 설정을 열고 일시적인 실패에는 재확인을 제공한다.
  ///
  /// - Parameters:
  ///   - error: 현재 위치를 확인하지 못한 이유다.
  ///   - presenter: 위치를 요청한 화면이다.
  ///   - retry: 사용자가 재확인을 선택했을 때 반복할 작업이다.
  static func showWalkingLocationProblem(
    _ error: LocationError,
    from presenter: UIViewController,
    retry: @escaping () -> Void
  ) {
    /// 위치 확인을 다시 시도하거나 설정으로 이동할 수 있는 안내창이다.
    let alert = UIAlertController(
      title: error.userMessage,
      message: "현재 위치에서 도보 경로를 찾으려면 위치 접근이 필요해요.",
      preferredStyle: .alert
    )
    switch error {
    case .denied:
      alert.addAction(UIAlertAction(title: "설정 열기", style: .default) { _ in
        guard let url = URL(string: UIApplication.openSettingsURLString) else { return }
        UIApplication.shared.open(url)
      })
    case .unavailable:
      alert.addAction(UIAlertAction(title: "현재 위치 다시 확인", style: .default) {
        [weak alert] _ in
        // 즉시 반환되는 위치도 경고창이 완전히 닫힌 뒤 처리한다.
        if let alert, alert.presentingViewController != nil {
          alert.dismiss(animated: true, completion: retry)
        } else {
          retry()
        }
      })
    case .restricted:
      break
    }
    alert.addAction(UIAlertAction(title: "닫기", style: .cancel))
    presenter.present(alert, animated: true)
  }
}
