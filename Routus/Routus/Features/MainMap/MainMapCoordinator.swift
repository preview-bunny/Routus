import CoreLocation
import UIKit

/// 메인 지도 탐색 흐름의 화면 전환과 위치 권한 흐름을 담당한다.
@MainActor
final class MainMapCoordinator: NSObject {
  /// 위치 권한 안내 확인 여부를 저장하는 키를 모아 둔다.
  private enum Constant {
    /// 위치 권한 안내를 이미 보았는지 저장하는 UserDefaults 키다.
    static let hasSeenLocationIntroKey = "routus.hasSeenLocationIntro"
  }

  /// 지도 위의 검색 화면이 점유하는 단계다. 장소 요청 상태는 ViewModel이 관리한다.
  private enum SearchSurface {
    /// 다른 모달을 열 수 있는 지도 화면이다.
    case map
    /// 검색어를 편집하는 전체 화면이다.
    case input
    /// 검색 결과를 표시하는 하단 시트다.
    case results
    /// 지역을 고르는 하단 시트다.
    case region
    /// 이전 화면이 닫히거나 새 화면이 표시될 때까지 기다리는 단계다.
    case transitioning
    /// 상세 또는 추천 조건 화면이 내비게이션에 표시된 단계다.
    case pushed
  }

  // MARK: Properties

  /// 실제 저장소가 열릴 때에만 진행 활동을 지도와 연결한다.
  private(set) var activities: ActivityNavigationCoordinator?

  /// 같은 좌표로 길찾기를 다시 열 때만 재사용할 도보 경로다.
  private let recentWalk = WalkingRoutePreview.RecentWalk()

  /// 홈 탭으로 전환을 요청하는 동작이다.
  var onShowHome: (() -> Void)?

  /// 홈 탭의 내비게이션 컨트롤러다.
  private let navigationController: UINavigationController
  /// 앱 전체에서 공유하는 서비스 묶음이다.
  private let dependencies: AppDependencies
  /// 첫 실행 여부 같은 간단한 값을 저장하는 UserDefaults다.
  private let defaults: UserDefaults
  /// 메인 지도의 검색과 길찾기 상태를 관리하는 ViewModel이다.
  private let viewModel: MainMapViewModel
  /// Coordinator가 연결한 메인 지도 화면이다.
  private weak var mainMapViewController: MainMapViewController?
  /// 진행 중인 현재 위치 확인 작업이다.
  private var locationTask: Task<Void, Never>?
  /// 제출한 검색어가 지역 이름인지 확인하는 작업이다.
  private var keywordLookupTask: Task<Void, Never>?
  /// 추천 입력에서 지도로 돌아온 뒤 전송할 요청을 만든다.
  private var searchAfterReturn: ActivitySearchInput?
  /// 추천 입력 화면으로 전달할 저장 장소 범위다.
  private var savedScope: [String]?
  /// 위치 확인 실패 후 직접 지역 선택으로 이어갈 조건이다.
  private var locatingActivity: ActivitySearchInput?
  /// 지도, 검색 입력, 검색 시트 사이의 현재 표시 단계다.
  private var searchSurface = SearchSurface.map
  /// UIKit이 현재 표시 중인 검색 컨트롤러나 시트다.
  private weak var searchModal: UIViewController?
  /// 결과 시트가 나타나는 동안 처음 선택한 다음 화면 전환이다.
  private var afterResultsPresentation: ((MainMapViewController) -> Void)?
  /// 화면 가장자리에 붙는 검색 결과 시트 전환이다.
  private let resultsTransition = BottomSheetTransition()
  /// 표시 중인 시트가 만들어졌을 때의 검색 요청 번호다.
  private var resultsGeneration: Int?
  /// 지역 선택이나 상세에서 돌아왔을 때 복원할 결과 시트 높이다.
  private var resultsHeight = BottomSheetTransition.Height.medium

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
    if let store = try? FileActivityStore.shared.get() {
      self.viewModel.observeDetailPreferences(in: store)
    }
    self.viewModel.preferredTypes = { [weak self] date in
      guard
        let favorites = self?.dependencies.favoritesStore as? CoreDataFavoritesStore,
        let store = try? FileActivityStore.shared.get()
      else {
        return nil
      }

      // 취향 기록이 없어도 일반 추천을 받을 수 있다.
      return try? store.preferredTypes(from: favorites, at: date)
    }
    self.viewModel.onActivitySearchExpired = { [weak self] ids in
      self?.showConditions(includedIDs: ids)
    }
    self.mainMapViewController = viewController
    viewController.viewModel = self.viewModel
    viewController.coordinator = self
    viewController.mapDisplay = self.dependencies.makeMapDisplay()
    if let store = try? FileActivityStore.shared.get() {
      self.activities = ActivityNavigationCoordinator(
        map: viewController,
        model: ActivityNavigationModel(
          store: store,
          notifications: LocalActivityNotificationService()
        )
      )
      self.activities?.onRoute = { [weak self] entry in
        guard let self, self.visibleMap != nil, !self.viewModel.isRouteActive else { return }

        /// 스토리보드를 읽는 동안에도 도보 조회를 진행한다.
        let preview = self.prepareWalkingPreview(entry)

        /// 복원한 실행의 좌표와 실제 위치로 도보 미리보기를 연다.
        let editor: WalkingDirectionsViewController = UIStoryboard(
          name: "WalkingDirections",
          bundle: nil
        )
          .instantiateViewController(identifier: "WalkingDirections")

        self.searchSurface = .pushed
        self.viewModel.prepareForDetailEntry()
        self.configureWalkingDirections(editor, preview: preview, map: nil, from: nil)
        self.navigationController.pushViewController(editor, animated: true)
      }
      (UIApplication.shared.delegate as? AppDelegate)?.activityMap = self
      self.activities?.location = self.dependencies.locationService
      self.activities?.onFindShorter = { [weak self] in
        guard let self else { return }

        self.viewModel.resetPlaceSearch()
        self.navigationController.popToRootViewController(animated: false)
        self.openRecommendationConditions(editing: false)
      }
    }

    self.navigationController.delegate = self
    self.navigationController.setNavigationBarHidden(true, animated: false)
    // 내비게이션 바를 숨겨도 화면 가장자리 스와이프로 뒤로 갈 수 있게 한다.
    self.navigationController.interactivePopGestureRecognizer?.delegate = self

    self.dependencies.locationService.onAuthorizationChange = { [weak self] status in
      self?.locationAuthorizationDidChange(to: status)
    }
  }

  /// 종료 전에는 진행 카드를, 종료 후에는 직접 완료 확인을 연다.
  ///
  /// - Parameter date: 종료 예정 시각과 비교할 알림 진입 시각이다.
  func openPendingActivity(at date: Date = Date()) {
    guard
      let app = UIApplication.shared.delegate as? AppDelegate,
      let id = app.pendingActivityID
    else {
      return
    }
    guard
      let active = self.activities?.model.store.activeExecution(),
      active.executionID == id
    else {
      app.pendingActivityID = nil
      return
    }
    guard !self.viewModel.isRouteActive else { return }

    self.onShowHome?()
    guard let map = self.visibleMap, !self.isPresentingModal else { return }

    app.pendingActivityID = nil
    map.refreshActivity()
    if active.schedule.endAt <= date {
      self.activities?.showReview(active, at: date)
    } else {
      self.activities?.showMenu()
    }
  }

  // MARK: - 첫 실행 위치 권한 (S1-1)

  /// 지도가 처음 표시될 때 호출한다. 권한이 이미 있으면 현재 위치로 지도를 맞춘다.
  func mapDidAppearFirstTime() {
    switch self.dependencies.locationService.authorizationStatus {
    case .notDetermined:
      /// 위치 권한 안내를 이미 보았는지 나타낸다.
      let hasSeenIntro = self.defaults.bool(forKey: Constant.hasSeenLocationIntroKey)
      if !hasSeenIntro {
        self.mainMapViewController?.setLocationIntroVisible(true)
      }
    case .authorizedWhenInUse, .authorizedAlways:
      self.refreshCurrentLocation(moveCamera: true, showsErrors: true)
    case .denied:
      self.presentLocationProblem(.denied)
    case .restricted:
      self.presentLocationProblem(.restricted)
    @unknown default:
      break
    }
  }

  /// `계속`을 누르면 안내 카드를 닫은 뒤 iOS 위치 권한 팝업을 요청한다.
  ///
  /// 권한을 요청하기 전에 사용자가 안내를 확인했다는 기록을 저장한다.
  func continueFromLocationIntro() {
    self.mainMapViewController?.setLocationIntroVisible(false) { [weak self] in
      /// 안내 확인을 기록하고 권한 요청을 이어갈 Coordinator다.
      guard let self else { return }

      self.defaults.set(true, forKey: Constant.hasSeenLocationIntroKey)
      self.dependencies.locationService.requestWhenInUseAuthorizationIfNeeded()
    }
  }

  /// 위치 권한이 바뀌면 현재 위치를 확인하거나 거부 안내를 보여준다.
  ///
  /// - Parameter status: 새 위치 권한 상태.
  private func locationAuthorizationDidChange(to status: CLAuthorizationStatus) {
    /// 상세에서 요청한 권한 결과는 해당 화면이 직접 처리한다.
    let selected = self.navigationController.tabBarController?.selectedViewController
    /// 즐겨찾기에서 진입한 상세도 현재 탭을 기준으로 확인한다.
    let active = (selected as? UINavigationController) ?? self.navigationController
    guard
      !(active.topViewController is WalkingOriginPresenting),
      self.locationTask == nil,
      !self.viewModel.isRouteActive,
      !(active.topViewController is WalkingDirectionsViewController)
    else {
      return
    }

    switch status {
    case .authorizedWhenInUse, .authorizedAlways:
      self.refreshCurrentLocation(moveCamera: true, showsErrors: true)
    case .denied, .restricted:
      // 처음 요청에서 거부한 경우에도 지도 탐색은 계속할 수 있다.
      guard
        self.defaults.bool(forKey: Constant.hasSeenLocationIntroKey)
      else {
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

  /// 위치를 확인한 뒤 지도와 검색 기준을 내 위치로 돌린다.
  func returnToUserLocation() {
    guard !self.viewModel.isRouteActive else { return }

    self.cancelPendingInput()
    self.requestCurrentCoordinate(showsErrors: true, retry: { [weak self] in
      self?.returnToUserLocation()
    }) { [weak self] coordinate in
      self?.viewModel.returnToUserLocation(at: coordinate)
    }
  }

  /// 선택 지역이나 현재 위치를 기준으로 가까운 곳을 검색한다.
  func searchNearby() {
    guard self.searchSurface == .map || self.searchSurface == .results else { return }

    self.cancelPendingInput()
    self.submitAtSearchCenter { .nearby(center: $0) }
  }

  /// 현재 위치를 확인해 지도에 반영한다.
  ///
  /// - Parameters:
  ///   - moveCamera: 확인한 위치로 지도를 옮길지 여부.
  ///   - showsErrors: 실패했을 때 오류 안내를 보여줄지 여부.
  private func refreshCurrentLocation(moveCamera: Bool, showsErrors: Bool) {
    self.requestCurrentCoordinate(showsErrors: showsErrors) { [weak self] coordinate in
      guard
        let self = self
      else {
        return
      }

      self.viewModel.updateUserCoordinate(coordinate)
      if moveCamera, self.viewModel.region == nil, self.searchSurface == .map {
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
    /// 현재 위치를 확인할 서비스다.
    let service = self.dependencies.locationService
    self.locationTask = Task { [weak self] in
      defer {
        if !Task.isCancelled {
          self?.locationTask = nil
        }
      }

      do {
        /// 확인한 현재 위치 좌표다.
        let coordinate = try await service.currentCoordinate()

        guard
          !Task.isCancelled
        else {
          return
        }

        onSuccess(coordinate)
      } catch is CancellationError {
        return
      } catch {
        guard showsErrors, !Task.isCancelled else { return }

        self?.presentLocationProblem(error as? LocationError ?? .unavailable, retry: retry)
      }
    }
  }

  // MARK: - 화면 전환

  /// 검색창이 보이는 지도이며 선택된 탭이면 지도 컨트롤러를 돌려준다.
  ///
  /// - Returns: 모달 전환을 시작할 수 있는 지도 화면.
  private var visibleMap: MainMapViewController? {
    guard
      let map = self.mainMapViewController,
      self.navigationController.topViewController === map,
      map.viewIfLoaded?.window != nil
    else {
      return nil
    }

    if let tabs = self.navigationController.tabBarController,
      tabs.selectedViewController !== self.navigationController {
      return nil
    }
    return map
  }

  /// 지도 또는 상위 컨테이너에 다른 모달이 표시 중인지 나타낸다.
  private var isPresentingModal: Bool {
    self.mainMapViewController?.presentedViewController != nil
      || self.navigationController.presentedViewController != nil
      || self.navigationController.tabBarController?.presentedViewController != nil
  }

  /// 결과 시트가 열려 있으면 닫기가 끝난 뒤 다음 화면을 띄운다.
  ///
  /// - Parameter next: 지도에서 실행할 다음 전환.
  private func leaveResults(then next: @escaping (MainMapViewController) -> Void) {
    guard let map = self.visibleMap else { return }

    switch self.searchSurface {
    case .map:
      guard !self.isPresentingModal else { return }

      self.searchSurface = .transitioning
      next(map)
    case .results:
      guard
        let sheet = self.searchModal as? SearchResultsViewController,
        sheet.presentedViewController == nil
      else {
        return
      }

      self.resultsHeight = self.resultsTransition.height
      self.dismissSearchModal { [weak self, weak map] in
        guard let self, let map, self.visibleMap === map, !self.isPresentingModal else { return }

        next(map)
      }
    case .transitioning:
      guard
        self.searchModal is SearchResultsViewController,
        self.searchModal?.isBeingPresented == true,
        self.afterResultsPresentation == nil
      else {
        return
      }

      self.afterResultsPresentation = next
    default:
      break
    }
  }

  /// 사용자 동작으로 모달을 닫고 닫기 애니메이션이 완료된 뒤 다음 행동을 실행한다.
  ///
  /// - Parameters:
  ///   - beforeDismiss: 전환을 확보한 직후, 모달이 닫히기 전에 실행할 동작이다.
  ///   - completion: 지도에서 이어서 실행할 동작이다.
  private func dismissSearchModal(
    beforeDismiss: () -> Void = {},
    completion: @escaping () -> Void
  ) {
    guard
      let modal = self.searchModal,
      !modal.isBeingPresented,
      !modal.isBeingDismissed,
      let presenter = modal.presentingViewController
    else {
      return
    }

    self.searchSurface = .transitioning
    beforeDismiss()
    modal.viewIfLoaded?.endEditing(true)
    presenter.dismiss(animated: true) { [weak self] in
      guard let self, self.searchModal === modal else { return }

      self.searchModal = nil
      completion()
      if self.searchSurface == .transitioning {
        self.searchSurface = .map
      }
      self.syncSearchResults()
    }
  }

  /// 결과 시트를 닫은 뒤 빈 검색 바에서 검색 입력을 시작한다.
  ///
  /// - Parameter selectingRegion: 장소 대신 검색 기준 지역만 찾을지 여부다.
  func openPlaceSearch(selectingRegion: Bool = false) {
    self.leaveResults { [weak self] map in
      self?.cancelPendingInput()
      map.showPlaceSearch(selectingRegion: selectingRegion)
    }
  }

  /// 검색 세그웨이가 여는 화면에 기록과 제출·닫기 동작을 연결한다.
  ///
  /// - Parameters:
  ///   - search: 스토리보드 참조가 생성한 장소 검색 화면이다.
  ///   - selectingRegion: 장소 대신 검색 기준 지역만 찾을지 여부다.
  func preparePlaceSearch(_ search: PlaceSearchViewController, selectingRegion: Bool) {
    self.searchSurface = .input
    self.searchModal = search
    search.isRegionSearch = selectingRegion
    search.recentSearchStore = self.dependencies.recentSearchStore
    search.onSubmit = { [weak self, weak search] keyword in
      guard let self, let search, self.searchModal === search else { return }

      self.acceptKeyword(keyword, selectingRegion: selectingRegion)
    }
    search.onClose = { [weak self, weak search] in
      guard
        let self,
        let search,
        self.searchModal === search,
        self.searchSurface == .input
      else {
        return
      }

      self.locatingActivity = nil
      self.dismissSearchModal {}
    }
  }

  /// 열린 검색 창에서 입력한 검색어를 확정한다.
  ///
  /// - Parameters:
  ///   - rawKeyword: 검색 바 또는 최근 기록에서 고른 검색어다.
  ///   - selectingRegion: 장소 대신 검색 기준 지역만 찾을지 여부다.
  private func acceptKeyword(_ rawKeyword: String, selectingRegion: Bool) {
    /// 앞뒤 공백을 제거한 실제 검색어다.
    let keyword = rawKeyword.trimmingCharacters(in: .whitespacesAndNewlines)
    guard
      !keyword.isEmpty,
      self.searchSurface == .input,
      self.searchModal?.isBeingPresented == false
    else {
      return
    }

    self.dependencies.recentSearchStore.add(keyword)
    self.dismissSearchModal { [weak self] in
      self?.submitKeywordSearch(keyword, selectingRegion: selectingRegion)
    }
  }

  /// 저장 탭의 필터와 관계없이 전달된 저장 장소 전체에서 추천을 시작한다.
  ///
  /// - Parameter ids: 저장한 장소 ID 목록이다.
  func openSavedRecommendations(_ ids: [String]) {
    guard !ids.isEmpty, !self.viewModel.isRouteActive else { return }

    self.onShowHome?()
    self.showConditions(includedIDs: ids)
  }

  /// 조건을 수정할 때는 현재 탐색의 저장 장소 범위를 유지한다.
  func openRecommendationConditions() {
    self.openRecommendationConditions(editing: true)
  }

  /// 메인 진입은 기본 30분을 전달하고 조건 수정은 마지막 입력을 복원한다.
  ///
  /// - Parameter editing: 적용했던 조건을 다시 편집하는지 나타낸다.
  func openRecommendationConditions(editing: Bool) {
    self.showConditions(
      includedIDs: editing ? self.viewModel.currentActivitySearch?.includedIDs : nil,
      editing: editing
    )
  }

  /// 추천 조건을 열기 전에 표시 중인 검색 결과 시트를 닫는다.
  ///
  /// - Parameters:
  ///   - includedIDs: 추천 대상 장소의 식별자 목록이며 nil이면 전체를 대상으로 한다.
  ///   - editing: 기존 조건을 수정하는 경우 참이다.
  private func showConditions(includedIDs: [String]?, editing: Bool = true) {
    self.leaveResults { [weak self] map in
      self?.savedScope = includedIDs
      self?.searchSurface = .pushed
      map.showRecommendationConditions(editing: editing)
    }
  }

  /// 현재 검색 결과에 해당하는 하단 시트를 표시하거나 갱신한다.
  func syncSearchResults() {
    switch self.searchSurface {
    case .map:
      guard
        self.keywordLookupTask == nil,
        self.viewModel.isResultsSheetVisible,
        let map = self.visibleMap,
        !self.isPresentingModal
      else {
        return
      }

      /// 기존 셀과 시트 레이아웃을 정의한 스토리보드다.
      let storyboard = UIStoryboard(name: "SearchResults", bundle: nil)

      /// 검색 모드와 장소 목록을 공유하는 시트다.
      let results = storyboard.instantiateViewController(
        identifier: "SearchResults"
      ) as SearchResultsViewController

      self.resultsGeneration = self.viewModel.searchGeneration
      results.viewModel = self.viewModel
      results.coordinator = self
      self.resultsTransition.configure(results, height: self.resultsHeight)
      self.resultsTransition.onClose = { [weak self] in self?.closeSearchResults() }
      self.searchSurface = .transitioning
      self.searchModal = results
      map.present(results, animated: true) { [weak self, weak results] in
        guard let self, let results, self.searchModal === results else { return }

        self.searchSurface = .results
        if let next = self.afterResultsPresentation {
          self.afterResultsPresentation = nil
          self.leaveResults(then: next)
        } else {
          self.syncSearchResults()
        }
      }
    case .results:
      if self.resultsGeneration == self.viewModel.searchGeneration,
        self.viewModel.isResultsSheetVisible {
        (self.searchModal as? SearchResultsViewController)?.renderResults()
      } else {
        self.dismissSearchModal {}
      }
    default:
      break
    }
  }

  /// 사용자가 닫기를 누르면 결과는 유지하고 시트의 표시 상태를 내린다.
  func closeSearchResults() {
    guard
      self.searchModal is SearchResultsViewController,
      self.searchSurface == .results || self.searchModal?.isBeingPresented == true
    else {
      return
    }

    self.afterResultsPresentation = nil
    self.resultsHeight = .medium
    self.viewModel.closeSheet()
  }

  /// 결과가 있는 지도에서 빈 곳을 탭하면 결과 시트를 열거나 닫는다.
  func handleBlankMapTap() {
    guard
      self.keywordLookupTask == nil,
      self.searchSurface == .map || self.searchSurface == .results
    else {
      return
    }

    self.viewModel.handleBlankMapTap()
  }

  /// 적용했던 추천 조건과 해당 화면의 제출 동작을 연결한다.
  ///
  /// - Parameters:
  ///   - viewController: 시트를 닫은 뒤 열리는 추천 조건 화면이다.
  ///   - editing: 적용한 추천 조건을 다시 편집하는지 나타낸다.
  func prepareRecommendationConditions(
    _ viewController: QuickSearchConditionsViewController,
    editing: Bool
  ) {
    self.cancelPendingInput()

    /// 새 탐색은 30분으로 시작하고 결과에서 다시 열면 적용한 조건을 사용한다.
    let criteria = editing && self.viewModel.recommendationCriteria.time != nil
      ? self.viewModel.recommendationCriteria : RecommendationCriteria()

    /// 일반 신규 추천에만 한 번 전달할 대기 화면 선택이다.
    let store = !editing && self.savedScope == nil ? try? FileActivityStore.shared.get() : nil
    viewController.viewModel = QuickSearchConditionsViewModel(
      criteria: criteria,
      supportsMinutePreferences: true,
      pendingActivity: store?.pendingActivity
    )
    store?.pendingActivity = nil
    viewController.hidesBottomBarWhenPushed = true
    viewController.onSubmit = { [weak self, weak viewController] criteria in
      guard
        let self,
        let viewController,
        self.searchSurface == .pushed,
        self.navigationController.topViewController === viewController
      else {
        return
      }
      guard
        let input = ActivitySearchInput.submitted(
          criteria: criteria,
          includedIDs: self.savedScope
        )
      else {
        return
      }

      self.viewModel.beginRecommendationWait(for: input)
      self.resultsHeight = .medium
      self.searchAfterReturn = input
      self.navigationController.popToRootViewController(animated: true)
    }
  }

  /// 장소 검색 화면에서 조회한 후보를 기존 지역 선택 시트에 표시한다.
  ///
  /// - Parameters:
  ///   - regions: 선택할 지역 후보 목록이다.
  ///   - errorMessage: 지역 조회에 실패한 경우 표시할 문구다.
  private func openRegionSelection(_ regions: [SearchRegion], errorMessage: String?) {
    self.leaveResults { [weak self] map in
      guard let self else { return }

      /// 동네와 역을 표시할 지역 선택 스토리보드다.
      let storyboard = UIStoryboard(name: "RegionSelection", bundle: nil)

      /// 지역 선택을 표시하는 시트다.
      let regionSelection = storyboard.instantiateViewController(
        identifier: "RegionSelectionViewController"
      ) as RegionSelectionViewController

      regionSelection.modalPresentationStyle = .overFullScreen
      regionSelection.modalTransitionStyle = .crossDissolve
      regionSelection.regions = regions
      regionSelection.errorMessage = errorMessage
      regionSelection.onSelect = { [weak self, weak regionSelection] region in
        guard
          let self,
          let regionSelection,
          self.searchSurface == .region,
          self.searchModal === regionSelection
        else {
          return
        }

        /// 이전 요청을 지우기 전에 최초 마감과 저장 범위를 보존한다.
        let input = self.locatingActivity ?? self.viewModel.currentActivitySearch
        self.dismissSearchModal(beforeDismiss: {
          self.resetSearchForRegionChange()
        }, completion: { [weak self] in
          guard let self else { return }

          self.locatingActivity = nil
          self.searchSurface = .map
          self.viewModel.selectRegion(region, resuming: input)
        })
      }
      regionSelection.onClose = { [weak self, weak regionSelection] in
        guard
          let self,
          let regionSelection,
          self.searchSurface == .region,
          self.searchModal === regionSelection
        else {
          return
        }

        self.locatingActivity = nil
        self.dismissSearchModal {}
      }
      self.searchModal = regionSelection
      map.present(regionSelection, animated: true) { [weak self, weak regionSelection] in
        guard let self, let regionSelection, self.searchModal === regionSelection else { return }

        self.searchSurface = .region
      }
    }
  }

  /// 지역 선택을 확정했을 때 검색 요청과 결과 화면의 복귀 상태를 정리한다.
  private func resetSearchForRegionChange() {
    self.viewModel.resetPlaceSearch()
    self.cancelPendingInput()
    self.resultsHeight = .medium
    self.resultsTransition.onClose = nil
  }

  /// 조건 검색에서 활동 추천이 있는 장소는 추천 상세로 열고, 그 외에는 일반 상세로 연다.
  ///
  /// - Parameters:
  ///   - place: 지도 결과나 즐겨찾기에서 선택한 장소다.
  ///   - mode: 장소가 나온 검색 모드다. 즐겨찾기는 일반 상세를 여는 `.keyword`를 사용한다.
  func openPlace(_ place: Place, mode: PlaceSearchMode) {
    /// 현재 탭에서 장소 상세를 열 내비게이션이다.
    let activeNavigation = self.navigationController.tabBarController?.selectedViewController
      as? UINavigationController ?? self.navigationController

    if activeNavigation !== self.navigationController {
      guard
        mode == .keyword,
        let favorites = activeNavigation.topViewController as? FavoritesViewController
      else {
        return
      }

      favorites.showPlaceDetail(for: place)
      return
    }

    guard self.keywordLookupTask == nil else { return }

    self.leaveResults { [weak self] map in
      self?.searchSurface = .pushed
      self?.viewModel.highlightForDetail(place)
      if mode == .conditions && place.recommendation != nil {
        map.showRecommendationDetail(for: place)
      } else {
        map.showPlaceDetail(for: place)
      }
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
    viewController.walkingCoordinator = self
    viewController.originService = self.dependencies.locationService
    viewController.makeMapDisplay = self.dependencies.makeMapDisplay
    viewController.configure(
      with: place,
      isFavorite: isFavorite,
      onToggleFavorite: { try store.toggleFavorite($0) },
      onStartWalkingRoute: { [weak self] place in
        self?.startWalkingRoute(to: place)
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
    self.connectRecommendationDetail(viewController, place: place)
  }

  /// 추천 상세에 현재 탐색을 연결하고 지도 복귀 위치는 덮어쓰지 않는다.
  ///
  /// - Parameters:
  ///   - viewController: 선택한 활동의 상세 화면이다.
  ///   - place: 목록 또는 가격 비교에서 선택한 장소다.
  private func connectRecommendationDetail(
    _ viewController: RecommendationDetailViewController,
    place: Place
  ) {
    viewController.viewModel?.isSavedPlaceSearch = self.viewModel.isSavedPlaceSearch
    viewController.viewModel?.context = self.viewModel.recommendationContext(for: place)
    if let activities = self.activities, viewController.viewModel?.context != nil {
      viewController.activityValidator = ActivityRouteValidator(
        locationService: self.dependencies.locationService,
        walkingService: self.dependencies.walkingRouteService
      )
      viewController.decisionCoordinator = ActivityDecisionCoordinator { place, date, schedule in
        try activities.model.decision(place: place, at: date, schedule: schedule)
      }
      viewController.decisionCoordinator?.onSaved = { [weak self] in
        guard let self else { return }

        self.viewModel.resetPlaceSearch()
        self.navigationController.popToRootViewController(animated: true)
      }
    }
    viewController.walkingCoordinator = self
    viewController.originService = self.dependencies.locationService
    viewController.makeMapDisplay = self.dependencies.makeMapDisplay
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
    try self.dependencies.favoritesStore.toggleFavorite(
      place,
      placeOnly: self.viewModel.isSavedPlaceSearch
    )
  }

  // MARK: - 검색과 길찾기

  /// 검색 화면이 닫힌 뒤 검색어가 지역인지 확인해 다음 화면으로 연결한다.
  ///
  /// - Parameters:
  ///   - keyword: 사용자가 확정한 검색어다.
  ///   - selectingRegion: 장소 대신 검색 기준 지역만 찾을지 여부다.
  private func submitKeywordSearch(_ keyword: String, selectingRegion: Bool) {
    /// 검색어와 일치하는 동네나 역을 확인할 서비스다.
    let regionSearchService = self.dependencies.regionSearchService
    self.keywordLookupTask = Task { [weak self] in
      /// 지역 후보 또는 조회 오류를 보관한다.
      let lookup: Result<[SearchRegion], Error>

      do {
        lookup = .success(try await regionSearchService.searchRegions(matching: keyword))
      } catch {
        lookup = .failure(error)
      }

      guard let self, !Task.isCancelled else { return }

      self.keywordLookupTask = nil
      /// 지역 검색으로 조회한 동네와 역 후보 목록이다.
      let regions = (try? lookup.get()) ?? []
      if selectingRegion {
        /// 지역만 검색할 때는 서비스 오류를 선택 시트에 표시한다.
        let errorMessage: String?
        if case let .failure(error) = lookup {
          errorMessage = (error as? ServiceError)?.userMessage ?? "지역을 검색하지 못했어요"
        } else {
          errorMessage = nil
        }
        self.openRegionSelection(regions, errorMessage: errorMessage)
        return
      }

      /// 일반 검색에서는 이름이 검색어와 일치하는 후보만 지역 선택에 사용한다.
      let matches = regions.filter { $0.matchesSearchKeyword(keyword) }
      if !matches.isEmpty {
        self.openRegionSelection(matches, errorMessage: nil)
        return
      }

      self.resultsHeight = .medium
      self.viewModel.beginKeywordLookup()
      self.submitAtSearchCenter { center in
        .keyword(
          center: center,
          keyword: keyword,
          filters: SearchFilters(maxDistanceMeters: SearchFilters.defaultRadiusMeters)
        )
      }
    }
  }

  /// 선택한 지역이 없으면 위치를 확인한 다음 공통 기준으로 검색한다.
  ///
  /// - Parameter makeRequest: 확인한 기준 좌표와 적용한 조건으로 검색 요청을 만드는 함수다.
  private func submitAtSearchCenter(_ makeRequest: @escaping (Coordinate) -> PlaceSearchRequest) {
    self.locatingActivity = nil
    self.resolveCenter { [weak self] in
      self?.viewModel.submitSearchAtCenter(makeRequest)
    }
  }

  /// 선택한 지역 또는 확인된 기기 위치가 있을 때만 검색을 진행한다.
  ///
  /// - Parameter submit: 기준점 확정 후 실행할 검색이다.
  private func resolveCenter(_ submit: @escaping () -> Void) {
    if self.viewModel.region != nil {
      submit()
      return
    }

    self.requestCurrentCoordinate(showsErrors: true, retry: { [weak self] in
      self?.resolveCenter(submit)
    }) { [weak self] coordinate in
      guard let self else { return }

      /// 지도를 기본 화면에서 현재 위치로 처음 옮겨야 하는지 나타낸다.
      let isFirstFix = self.viewModel.userCoordinate == nil
      self.viewModel.updateUserCoordinate(coordinate)
      if isFirstFix {
        self.viewModel.moveCamera(to: coordinate)
      }
      submit()
    }
  }

  /// 새 입력에 앞서 이전 검색의 지역 조회와 위치 확인을 정리한다.
  private func cancelPendingInput() {
    self.locatingActivity = nil
    self.viewModel.cancelRecommendationWait()
    self.cancelKeywordLookup()
    self.locationTask?.cancel()
    self.locationTask = nil
  }

  /// 화면 전환이나 새 입력이 시작되면 이전 키워드 확인 작업을 무효화한다.
  private func cancelKeywordLookup() {
    self.keywordLookupTask?.cancel()
    self.keywordLookupTask = nil
    self.searchAfterReturn = nil
    self.viewModel.endKeywordLookup()
  }

  /// 장소 공유 창을 열고 사용자가 전송할 앱을 직접 고르게 한다.
  ///
  /// - Parameters:
  ///   - content: 선택한 장소의 공개 정보다.
  ///   - presenter: 공유 창을 표시할 상세 화면이다.
  ///   - button: iPad에서 공유 창의 기준이 되는 버튼이다.
  static func presentPlaceShare(
    _ content: PlaceShareContent,
    from presenter: UIViewController,
    source button: UIButton
  ) {
    guard presenter.presentedViewController == nil else { return }

    /// 장소 정보만 전달하는 시스템 공유 창이다.
    let sheet = UIActivityViewController(activityItems: [content.text], applicationActivities: nil)
    sheet.popoverPresentationController?.sourceView = button
    sheet.popoverPresentationController?.sourceRect = button.bounds
    presenter.present(sheet, animated: true)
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
    guard
      let sheet = presenter.storyboard?.instantiateViewController(
        withIdentifier: "WalkingRouteDetails"
      ) as? WalkingRouteDetailsViewController
    else {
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
  ///   - map: 상세에서 미리 준비한 길찾기 지도다.
  static func prepareStandaloneDirections(
    _ editor: WalkingDirectionsViewController,
    detail: PlaceDetailViewModel,
    map: MapDisplaying?
  ) {
    /// 길찾기와 안내 지도에서 함께 사용할 서비스다.
    let dependencies = AppDependencies()
    /// 정확한 좌표가 없으면 길찾기 화면에서 상세 주소를 조회한다.
    let destination = detail.destinationCoordinate.map { detail.destination(at: $0) }
    editor.destinationAddress = detail.place.details?.address
    editor.configure(dependencies: dependencies, destination: destination, map: map)
    editor.onStartGuidance = { [weak editor] origin, resolved, route in
      guard let editor, editor.presentedViewController == nil else { return }

      /// 지도 탭에서 쓰는 화면을 독립적인 안내 화면으로 사용한다.
      let storyboard = UIStoryboard(name: "MainMap", bundle: nil)
      guard
        let map = storyboard.instantiateViewController(
          withIdentifier: "MainMapViewController"
        ) as? MainMapViewController
      else {
        assertionFailure("메인 지도 스토리보드 연결을 확인해 주세요.")
        return
      }

      /// 출발·도착 교환으로 바뀐 목적지는 확인한 이름과 좌표를 그대로 사용한다.
      let place = editor.hasSelectedDestination
        ? resolved : detail.destination(at: resolved.coordinate)

      /// 기존 지도 탭이 없는 경우에만 안내용 지도 상태를 만든다.
      let model = MainMapViewModel(
        placeSearchService: dependencies.placeSearchService,
        walkingRouteService: dependencies.walkingRouteService
      )

      map.viewModel = model
      map.startGuidance(from: editor, currentLocation: origin, destination: place, route: route)
      if map.mapDisplay == nil {
        map.mapDisplay = dependencies.makeMapDisplay()
      }
      map.onEndGuidance = { [weak editor] in
        editor?.dismiss(animated: true)
      }
      map.modalPresentationStyle = .fullScreen
      editor.present(map, animated: false)
    }
  }

  /// 현재 위치를 확인하고 추천 상세에서 먼저 시작한 조회가 있으면 이어받는다.
  ///
  /// - Parameter place: 상세에서 선택한 원본 목적지다.
  func startWalkingRoute(to place: Place) {
    /// 즐겨찾기 상세에서도 진입한 탭의 내비게이션을 유지한다.
    let selected = self.navigationController.tabBarController?.selectedViewController
    /// 현재 상세가 속한 내비게이션이다.
    let navigation = (selected as? UINavigationController) ?? self.navigationController
    guard let detail = navigation.topViewController as? WalkingOriginPresenting else { return }

    detail.confirmWalkingOrigin { [weak self, weak detail] origin in
      guard let self, let detail else { return }

      /// 위치 확인을 마친 뒤에만 전달할 출발지와 목적지다.
      let entry = WalkingRouteEntry(origin: origin, destination: place)
      detail.performSegue(
        withIdentifier: detail.walkingSegueID,
        sender: detail.originRequest.takePreview(for: entry) ?? self.prepareWalkingPreview(entry)
      )
    }
  }

  /// 위치 확인 직후 화면 생성에 앞서 경로를 준비한다.
  ///
  /// - Parameter entry: 권한과 위치 확인을 마친 두 지점이다.
  /// - Returns: 길찾기 화면에서 그대로 사용할 도보 조회 상태다.
  func prepareWalkingPreview(_ entry: WalkingRouteEntry) -> WalkingRoutePreview {
    /// 새 화면에만 연결할 조회 상태다.
    let preview = WalkingRoutePreview(recent: self.recentWalk)
    preview.prepare(entry, using: self.dependencies.walkingRouteService)
    return preview
  }

  /// 상세에서 미리 준비할 지도 객체를 만든다.
  ///
  /// - Returns: 현재 지도 탭과 같은 설정의 새 길찾기 지도다.
  func makeWalkingMap() -> MapDisplaying {
    return self.dependencies.makeMapDisplay()
  }

  /// 두 상세 화면의 길찾기 전환에 같은 위치와 안내 시작 동작을 연결한다.
  ///
  /// - Parameters:
  ///   - viewController: 스토리보드에서 열린 길찾기 화면이다.
  ///   - preview: 상세에서 두 지점을 확인하고 먼저 시작한 조회다.
  ///   - map: 상세에서 미리 준비한 길찾기 지도다.
  ///   - source: 상세가 속한 탭의 내비게이션이다.
  func configureWalkingDirections(
    _ viewController: WalkingDirectionsViewController,
    preview: WalkingRoutePreview,
    map: MapDisplaying?,
    from source: UINavigationController?
  ) {
    guard let entry = preview.entry else { return }

    /// 길안내를 열었던 탭의 내비게이션이다.
    let navigation = source ?? self.navigationController
    viewController.activities = self.activities
    viewController.initialOrigin = entry.origin
    viewController.configure(
      dependencies: self.dependencies,
      destination: entry.destination,
      preview: preview,
      map: map
    )
    viewController.onStartGuidance = { [weak self, weak navigation, weak viewController]
      origin, destination, route in
      guard
        let self,
        let navigation,
        let viewController,
        let mainMap = self.mainMapViewController,
        navigation.topViewController === viewController
      else {
        return
      }

      self.cancelPendingInput()
      self.resultsHeight = .medium
      UIView.performWithoutAnimation {
        if navigation !== self.navigationController {
          self.viewModel.prepareForDetailEntry()
          navigation.popToRootViewController(animated: false)
        }
        mainMap.startGuidance(
          from: viewController,
          currentLocation: origin,
          destination: destination,
          route: route
        )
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
    guard
      self.searchSurface == .map || self.searchSurface == .results,
      let presenter = self.topPresenter(),
      !(presenter is UIAlertController)
    else {
      return
    }

    /// 위치 문제를 알리는 경고 창이다.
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
          UIAlertAction(title: "설정 열기", style: .default) { [weak self, weak alert] _ in
            self?.afterDismissingAlert(alert) { [weak self] in
              self?.cancelPendingLocationSearch()
              self?.openSettings()
            }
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
    alert.addAction(UIAlertAction(title: "지역 직접 선택", style: .default) {
      [weak self, weak alert] _ in
      self?.afterDismissingAlert(alert) { [weak self] in
        self?.openPlaceSearch(selectingRegion: true)
      }
    })
    alert.addAction(UIAlertAction(title: "닫기", style: .cancel) { [weak self, weak alert] _ in
      self?.afterDismissingAlert(alert) { [weak self] in self?.cancelPendingLocationSearch() }
    })
    presenter.present(alert, animated: true)
  }

  /// UIKit이 위치 안내를 닫은 다음 검색 화면을 전환한다.
  ///
  /// - Parameters:
  ///   - alert: 자동으로 닫히는 위치 안내.
  ///   - action: 안내가 화면에서 사라진 뒤 처리할 동작.
  private func afterDismissingAlert(_ alert: UIAlertController?, action: @escaping () -> Void) {
    Task { @MainActor [weak alert] in
      if let transition = alert?.transitionCoordinator,
        transition.animate(alongsideTransition: nil, completion: { _ in action() }) {
        return
      }
      action()
    }
  }

  /// 위치 확인이나 검색 응답을 기다리는 추천을 취소하고 이전 지도로 복귀한다.
  func cancelRecommendation() {
    self.cancelPendingInput()
    self.syncSearchResults()
  }

  /// 위치 확인을 취소하고 이전 지도 결과를 다시 표시한다.
  private func cancelPendingLocationSearch() {
    self.locatingActivity = nil
    self.viewModel.cancelRecommendationWait()
    self.viewModel.endKeywordLookup()
    self.syncSearchResults()
  }

  /// 이 앱의 설정 화면을 연다.
  private func openSettings() {
    guard
      let url = URL(string: UIApplication.openSettingsURLString)
    else {
      return
    }

    UIApplication.shared.open(url)
  }

  /// 경고 창을 올릴 수 있는 가장 위의 화면을 찾는다.
  ///
  /// - Returns: 화면에 올라와 있는 가장 위의 뷰 컨트롤러. 없으면 nil이다.
  private func topPresenter() -> UIViewController? {
    /// 경고 창을 올릴 가장 위의 화면이다.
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
  /// 표시된 추천 상세의 설명을 연결하고 지도 복귀 시 진입 전의 탐색 상태를 복원한다.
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
    /// 카드, 마커와 뒤로 가기 모두 실제 표시된 상세를 기준으로 한다.
    let detail = viewController as? RecommendationDetailViewController
    self.viewModel.showDetailExplanation(detail?.viewModel?.explanation)

    // 상세·추천 조건에서 지도로 돌아오면 진입 직전의 탐색 상태를 복원한다.
    guard
      viewController === self.mainMapViewController
    else {
      return
    }
    guard self.searchSurface == .pushed || self.searchSurface == .map else { return }

    self.searchSurface = .transitioning
    self.viewModel.restoreAfterDetail()
    /// 조건을 제출한 경우 지도가 표시된 후 새 요청을 보낸다.
    let request = self.searchAfterReturn
    self.searchAfterReturn = nil
    self.searchSurface = .map
    if let request {
      self.locatingActivity = request
      self.resolveCenter { [weak self] in
        guard let self, let center = self.viewModel.searchCenter else { return }

        self.locatingActivity = nil
        self.viewModel.submitActivitySearch(request, center: center)
      }
    }
    self.syncSearchResults()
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

#if DEBUG
/// 현장 검증 파일의 공유와 삭제 확인 화면을 표시한다.
extension MainMapCoordinator {
  /// 파일을 외부로 보낼 대상은 사용자가 직접 선택한다.
  ///
  /// - Parameters:
  ///   - url: 기기 내부의 기록 파일이다.
  ///   - button: 공유 화면의 기준 버튼이다.
  func shareDebugLog(_ url: URL, from button: UIButton) {
    /// 시스템 공유 화면이다.
    let sheet = UIActivityViewController(activityItems: [url], applicationActivities: nil)
    sheet.popoverPresentationController?.sourceView = button
    sheet.popoverPresentationController?.sourceRect = button.bounds
    self.topPresenter()?.present(sheet, animated: true)
  }

  /// 마지막 CSV를 지우기 전에 사용자 선택을 확인한다.
  ///
  /// - Parameter confirmed: 사용자가 삭제를 선택하면 수행할 동작이다.
  func confirmDebugLogDeletion(_ confirmed: @escaping () -> Void) {
    /// 기록 삭제를 확인하는 경고창이다.
    let alert = UIAlertController(
      title: "도보 기록을 삭제할까요?",
      message: "공유하지 않은 기록은 복원할 수 없습니다.",
      preferredStyle: .alert
    )

    alert.addAction(UIAlertAction(title: "취소", style: .cancel))
    alert.addAction(UIAlertAction(title: "삭제", style: .destructive) { _ in confirmed() })
    self.topPresenter()?.present(alert, animated: true)
  }
}
#endif
