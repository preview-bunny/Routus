import UIKit

/// 메인 지도 화면. 입력을 ViewModel과 Coordinator에 전달하고 상태를 화면에 반영한다.
final class MainMapViewController: UIViewController {
  /// 화면 배치와 애니메이션에 쓰는 수치 상수를 모아 둔다.
  private enum Metric {
    /// 결과 시트 위쪽 모서리의 반지름.
    static let sheetCornerRadius: CGFloat = 24
    /// 화면 요소가 나타나고 사라지는 애니메이션 시간(초).
    static let animationDuration: TimeInterval = 0.25
    /// 결과 시트를 숨길 때 아래로 내리는 거리.
    static let sheetHiddenOffset: CGFloat = 48
  }

  // MARK: Outlets - 지도와 탐색 요소

  /// AI 추천과 가까운 곳 카드를 담은 스택.
  /// 지도를 현재 위치로 옮기는 버튼.
  /// 장소 검색 화면으로 이동하는 검색창.
  /// 카카오맵을 붙이는 영역.
  @IBOutlet private weak var mapContainerView: UIView!
  @IBOutlet private weak var searchBarView: UIView!
  /// 지도 상단에 검색어 또는 장소 검색 안내를 표시한다.
  @IBOutlet private weak var searchBarPrompt: UILabel!
  /// 검색 기준 지역을 직접 선택하는 버튼이다.
  @IBOutlet private weak var regionButton: UIButton!
  @IBOutlet private weak var locateButton: UIButton!
  @IBOutlet private weak var cardsStackView: UIStackView!

  // MARK: Outlets - 검색 상태 안내

  /// 실패한 검색을 다시 시도하는 버튼.
  /// 검색 상태를 설명하는 문구.
  /// 검색 중일 때 도는 로딩 표시.
  /// 검색 중, 결과 없음, 실패를 알리는 배너.
  @IBOutlet private weak var statusBannerView: UIView!
  @IBOutlet private weak var statusSpinner: UIActivityIndicatorView!
  @IBOutlet private weak var statusLabel: UILabel!
  @IBOutlet private weak var statusRetryButton: UIButton!

  /// 0건 안내에서 장소 검색 화면을 여는 버튼이다.
  @IBOutlet private weak var statusSearchButton: UIButton!
  /// 추천 0건 안내에서 조건을 수정하는 버튼이다.
  @IBOutlet private weak var statusConditionsButton: UIButton!

  // MARK: Outlets - 길찾기

  /// 안내 중 하단 패널 오른쪽 위에 놓이는 지도 조작 버튼 묶음이다.
  @IBOutlet private weak var routeControls: UIStackView!
  /// 현재 위치로 돌아가 이동을 따라가는 버튼이다.
  @IBOutlet private weak var routeLocateButton: UIButton!
  /// 안내 지도를 한 단계 확대하는 버튼이다.
  @IBOutlet private weak var routeZoomInButton: UIButton!
  /// 안내 지도를 한 단계 축소하는 버튼이다.
  @IBOutlet private weak var routeZoomOutButton: UIButton!
  /// 출발과 도착, 다음 이동 방향을 보여주는 안내창이다.
  @IBOutlet private weak var directionsCard: UIView!
  /// 안내 중 지도 상단을 고정 헤더 아래에 맞추는 제약이다.
  @IBOutlet private weak var guidanceMapTop: NSLayoutConstraint!
  /// 안내창 위쪽 4분의 1에 표시하는 출발과 도착 정보다.
  @IBOutlet private weak var directionsHeader: UILabel!
  /// 진행 방향이나 도착을 나타내는 아이콘이다.
  @IBOutlet private weak var directionsIcon: UIImageView!
  /// 현재 위치에서 다음 동작까지 남은 거리와 방향이다.
  @IBOutlet private weak var directionsMessage: UILabel!
  /// 작은 화면에서도 지도 공간을 확보하기 위한 안내창 높이다.
  @IBOutlet private weak var directionsHeight: NSLayoutConstraint!
  /// 도보 경로 정보와 안내 종료 버튼을 담은 패널이다.
  @IBOutlet private weak var routePanelView: UIView!
  /// 안내 중인 목적지 이름이다.
  @IBOutlet private weak var routeTitleLabel: UILabel!
  /// 남은 거리와 시간 또는 오류를 알리는 문구다.
  @IBOutlet private weak var routeInfoLabel: UILabel!
  /// 경로를 조회하는 동안 도는 로딩 표시다.
  @IBOutlet private weak var routeSpinner: UIActivityIndicatorView!
  /// 경로 전체를 한눈에 보여주는 버튼이다.
  @IBOutlet private weak var routeOverviewButton: UIButton!
  /// 실패한 경로 조회를 다시 시도하는 버튼이다.
  @IBOutlet private weak var routeRetryButton: UIButton!
  /// 길찾기 안내를 끝내는 버튼이다.
  @IBOutlet private weak var routeEndButton: UIButton!

  // MARK: Outlets - 결과 시트

  /// 검색 결과 장소 목록.
  /// 결과 시트를 접는 버튼.
  /// 결과 시트의 제목.
  /// 검색 결과 목록을 담은 하단 시트.
  @IBOutlet private weak var resultsSheetView: UIView!
  @IBOutlet private weak var sheetTitleLabel: UILabel!
  @IBOutlet private weak var sheetCloseButton: UIButton!
  @IBOutlet private weak var resultsTableView: UITableView!

  /// 추천 결과를 보고 적용한 조건을 다시 편집하는 버튼이다.
  @IBOutlet private weak var sheetConditionsButton: UIButton!

  // MARK: Outlets - 위치 권한 안내

  /// 첫 실행 위치 권한 안내 카드.
  /// 위치 권한 안내 뒤에 깔리는 어두운 배경.
  @IBOutlet private weak var dimView: UIView!
  @IBOutlet private weak var locationIntroCardView: UIView!

  // MARK: Dependencies

  /// 화면 상태를 관리하는 ViewModel. Coordinator가 전달한다.
  var viewModel: MainMapViewModel!
  /// 지도를 그리는 객체. Coordinator가 전달한다.
  var mapDisplay: MapDisplaying!
  /// 화면 전환을 맡는 Coordinator.
  weak var coordinator: MainMapCoordinator?
  /// 지도 탭 없이 시작한 안내를 마치고 길찾기 화면으로 돌아가는 동작이다.
  var onEndGuidance: (() -> Void)?

  // MARK: State

  /// 화면 읽기 기능으로 직전에 알린 안내 지점의 순번이다.
  private var announcedStepIndex: Int?
  /// 결과 목록에 현재 표시 중인 장소.
  private var renderedPlaces: [Place] = []
  /// 추천 행에 저장 상태를 표시하는 데 사용할 즐겨찾기 목록이다.
  private var savedFavorites: [FavoritePlace] = []
  /// 추천 저장과 취소 결과를 잠시 표시한다.
  private let favoriteToast = FavoriteToast()
  /// 목록에 선택 표시를 한 장소 ID.
  private var renderedSelectedPlaceID: String?
  /// 현재 행을 구성할 때 사용한 검색 모드다.
  private var renderedResultMode: PlaceSearchMode?
  /// 결과 시트가 화면에 보이는 상태인지 여부.
  private var isSheetShown = false
  /// 스크롤 위치를 복원하는 중인지 여부.
  private var isRestoringScrollOffset = false
  /// 지도 화면 전환이 끝나 실제 지도 크기로 경로를 맞출 수 있는 상태다.
  private var isMapVisible = false
  /// 지도 범위를 이미 맞춘 경로를 구분하는 키.
  private var fittedRouteKey: String?
  /// 첫 표시를 Coordinator에 알렸는지 여부.
  private var hasNotifiedFirstAppearance = false
  /// 앱 활성 상태 알림 관찰자 목록.
  private var activityObservers: [NSObjectProtocol] = []
  /// VoiceOver로 마지막에 안내한 상태 배너.
  private var lastAnnouncedBanner: StatusBanner?
  /// 지도 오류를 알리는 문구.
  private var mapMessageLabel: UILabel?
  /// 추천 결과 시트 아래에서 다음 후보 묶음을 여는 버튼이다.
  private lazy var moreRecommendationsButton: UIButton = {
    /// 공통 시트가 추천 결과를 보여줄 때 사용하는 버튼 설정이다.
    var configuration = UIButton.Configuration.glass()
    configuration.title = "다른 추천 보기"
    configuration.image = UIImage(systemName: "arrow.clockwise")
    configuration.imagePadding = 7
    configuration.baseForegroundColor = .routusTint
    return UIButton(configuration: configuration, primaryAction: UIAction { [weak self] _ in
      self?.viewModel.showMoreRecommendations()
    })
  }()

  // MARK: Lifecycle

  /// 화면이 메모리에 로드된 뒤 초기 설정을 한다.
  override func viewDidLoad() {
    super.viewDidLoad()
    self.configureAppearance()
    self.configureTableView()

    self.mapDisplay.delegate = self
    self.mapDisplay.attach(to: self.mapContainerView)

    self.viewModel.onChange = { [weak self] in
      self?.render()
    }
    self.render()
  }

  /// 화면이 나타나기 직전에 내비게이션 바 상태를 맞춘다.
  ///
  /// - Parameter animated: 애니메이션을 적용할지 여부.
  override func viewWillAppear(_ animated: Bool) {
    super.viewWillAppear(animated)
    self.navigationController?.setNavigationBarHidden(true, animated: animated)
    self.mapDisplay.setActive(true)
    self.observeAppActivity()
    self.refreshFavoriteRows()
  }

  /// 화면이 나타난 직후에 필요한 동작을 시작한다.
  ///
  /// - Parameter animated: 애니메이션을 적용할지 여부.
  override func viewDidAppear(_ animated: Bool) {
    super.viewDidAppear(animated)
    self.isMapVisible = true
    self.viewModel.setMapActive(UIApplication.shared.applicationState == .active)
    self.fitRouteIfNeeded()
    guard !self.hasNotifiedFirstAppearance else {
      return
    }
    self.hasNotifiedFirstAppearance = true
    self.coordinator?.mapDidAppearFirstTime()
  }

  /// 기기를 회전하면 사용 가능한 높이에 맞춰 안내창과 경로를 다시 배치한다.
  ///
  /// - Parameters:
  ///   - size: 회전 후 화면 크기(포인트)다.
  ///   - coordinator: 회전 애니메이션을 관리하는 객체다.
  override func viewWillTransition(
    to size: CGSize,
    with coordinator: UIViewControllerTransitionCoordinator
  ) {
    super.viewWillTransition(to: size, with: coordinator)
    guard self.isViewLoaded else { return }
    self.directionsHeight.constant = size.height >= 700 ? 128 : 96
    guard self.viewModel.isRouteActive else { return }
    coordinator.animate(alongsideTransition: nil) { [weak self] _ in
      guard let self, !self.viewModel.isLocationFocused else { return }
      self.fittedRouteKey = nil
      self.fitRouteIfNeeded()
    }
  }

  /// 화면이 사라지기 직전에 진행 중인 동작을 정리한다.
  ///
  /// - Parameter animated: 애니메이션을 적용할지 여부.
  override func viewWillDisappear(_ animated: Bool) {
    super.viewWillDisappear(animated)
    self.isMapVisible = false
    self.viewModel.setMapActive(false)
    self.mapDisplay.setActive(false)
    self.removeAppActivityObservers()
  }

  // MARK: - 화면 전환

  /// 스토리보드 세그웨이의 대상 화면을 코디네이터에 전달한다.
  ///
  /// - Parameters:
  ///   - segue: 스토리보드에서 실행할 전환이다.
  ///   - sender: 전환을 시작한 요소 또는 선택한 장소다.
  override func prepare(for segue: UIStoryboardSegue, sender: Any?) {
    super.prepare(for: segue, sender: sender)

    switch segue.destination {
    case let search as PlaceSearchViewController:
      self.coordinator?.preparePlaceSearch(search)
    case let conditions as QuickSearchConditionsViewController:
      self.coordinator?.prepareRecommendationConditions(conditions)
    case let recommendation as RecommendationDetailViewController:
      guard let place = sender as? Place else { return }
      self.coordinator?.prepareRecommendationDetail(recommendation, place: place)
    case let regionSelection as RegionSelectionViewController:
      self.coordinator?.prepareRegionSelection(
        regionSelection,
        initialQuery: sender as? RegionSelectionQuery
      )
    case let detail as PlaceDetailViewController:
      /// 결과 목록이나 지도 마커에서 선택한 장소다.
      guard let place = sender as? Place else { return }

      self.coordinator?.preparePlaceDetail(detail, place: place)
    default:
      break
    }
  }

  /// 지역 검색 결과 또는 위치 안내에서 스토리보드에 정의된 지역 선택 시트를 연다.
  ///
  /// - Parameter query: 장소 검색에서 찾은 지역 후보다. 위치 안내에서는 nil이다.
  func showRegionSelection(query: RegionSelectionQuery? = nil) {
    self.performSegue(withIdentifier: "ShowRegionSelection", sender: query)
  }

  /// 선택한 결과를 스토리보드의 상세 세그웨이로 전달한다.
  ///
  /// - Parameter place: 목록이나 마커에서 선택한 장소다.
  func showPlaceDetail(for place: Place) {
    self.performSegue(withIdentifier: "ShowPlaceDetail", sender: place)
  }

  /// 추천 결과에 연결된 장소와 활동의 상세 화면을 연다.
  ///
  /// - Parameter place: 결과 목록이나 마커에서 선택한 장소.
  func showRecommendationDetail(for place: Place) {
    self.performSegue(withIdentifier: "ShowRecommendationDetail", sender: place)
  }

  // MARK: Actions

  /// 일반 지도는 현재 위치로 이동하고 안내 중에는 내 위치 보기를 전환한다.
  ///
  /// - Parameter sender: 동작을 일으킨 버튼.
  @IBAction private func locateButtonDidTap(_ sender: UIButton) {
    if sender === self.routeLocateButton {
      if self.viewModel.routeCamera == nil { self.fittedRouteKey = nil }
      self.viewModel.toggleGuidanceLocation()
    } else {
      self.coordinator?.moveToCurrentLocation()
    }
  }

  /// 안내 지도에서 누른 버튼에 따라 한 단계 확대하거나 축소한다.
  ///
  /// - Parameter sender: 확대 또는 축소 버튼이다.
  @IBAction private func routeZoomDidTap(_ sender: UIButton) {
    /// 확대는 한 단계 증가하고 축소는 한 단계 감소한다.
    let delta = sender === self.routeZoomInButton ? 1 : -1
    self.viewModel.zoomRoute(by: delta, within: self.mapDisplay.zoomRange)
  }

  /// 현재 위치를 기준으로 가까운 곳을 검색한다.
  ///
  /// - Parameter sender: 동작을 일으킨 버튼.
  @IBAction private func nearbyDidTap(_ sender: UIButton) {
    self.coordinator?.searchNearby()
  }

  /// 실패한 검색을 같은 입력으로 다시 시도한다.
  ///
  /// - Parameter sender: 동작을 일으킨 버튼.
  @IBAction private func searchRetryDidTap(_ sender: UIButton) {
    self.viewModel.retrySearch()
  }

  /// 결과 시트만 접고 마커는 유지한다.
  ///
  /// - Parameter sender: 동작을 일으킨 버튼.
  @IBAction private func sheetCloseDidTap(_ sender: UIButton) {
    self.viewModel.closeSheet()
  }

  /// 현재 위치 따라가기를 해제하고 경로 전체를 다시 표시한다.
  ///
  /// - Parameter sender: 전체 경로 버튼이다.
  @IBAction private func routeOverviewDidTap(_ sender: UIButton) {
    self.fittedRouteKey = nil
    self.viewModel.showRouteOverview()
  }

  /// 실패한 경로 조회를 같은 목적지로 다시 시도한다.
  ///
  /// - Parameter sender: 동작을 일으킨 버튼.
  @IBAction private func routeRetryDidTap(_ sender: UIButton) {
    self.viewModel.retryWalkingRoute()
  }

  /// 길찾기 안내를 끝내고 이전 탐색 상태로 돌아간다.
  ///
  /// - Parameter sender: 동작을 일으킨 버튼.
  @IBAction private func routeEndDidTap(_ sender: UIButton) {
    self.viewModel.endWalkingRoute()
    self.onEndGuidance?()
  }

  /// 위치 권한 안내에서 허용하기를 눌러 시스템 권한 요청을 띄운다.
  ///
  /// - Parameter sender: 동작을 일으킨 버튼.
  @IBAction private func allowLocationDidTap(_ sender: UIButton) {
    self.coordinator?.allowLocationFromIntro()
  }

  /// 위치 권한 안내를 닫고 지도 탐색을 계속한다.
  ///
  /// - Parameter sender: 동작을 일으킨 버튼.
  @IBAction private func laterDidTap(_ sender: UIButton) {
    self.coordinator?.dismissLocationIntro()
  }

  // MARK: Public

  /// 첫 실행 위치 접근 안내(S1-1)를 지도 위에 표시하거나 닫는다.
  func setLocationIntroVisible(_ isVisible: Bool) {
    guard self.isViewLoaded else {
      return
    }
    UIView.animate(withDuration: Metric.animationDuration) {
      self.dimView.alpha = isVisible ? 1 : 0
      self.locationIntroCardView.alpha = isVisible ? 1 : 0
    } completion: { _ in
      self.dimView.isHidden = !isVisible
      self.locationIntroCardView.isHidden = !isVisible
    }
    self.dimView.isHidden = false
    self.locationIntroCardView.isHidden = false
    if isVisible {
      UIAccessibility.post(notification: .screenChanged, argument: self.locationIntroCardView)
    }
  }

  // MARK: Configure

  /// 지도 버튼과 결과 시트, 화면 하단에 붙는 도보 안내 패널의 모양을 설정한다.
  private func configureAppearance() {
    self.locateButton.setImage(UIImage(systemName: "location.fill"), for: .normal)
    self.routeControls.arrangedSubviews.forEach { Self.applyShadow(to: $0) }
    for button in [self.routeZoomInButton, self.routeZoomOutButton] {
      button?.configuration?.preferredSymbolConfigurationForImage = UIImage.SymbolConfiguration(
        pointSize: 17,
        weight: .semibold
      )
    }
    self.locateButton.tintColor = .brandGreen
    self.directionsHeight.constant = self.view.bounds.height >= 700 ? 128 : 96
    self.directionsMessage.adjustsFontSizeToFitWidth = true
    self.directionsHeader.adjustsFontSizeToFitWidth = true
    self.directionsIcon.isAccessibilityElement = false
    self.sheetCloseButton.setImage(UIImage(systemName: "xmark"), for: .normal)
    self.sheetCloseButton.tintColor = .label

    self.resultsSheetView.layer.cornerRadius = Metric.sheetCornerRadius
    self.resultsSheetView.layer.maskedCorners = [.layerMinXMinYCorner, .layerMaxXMinYCorner]

    self.routePanelView.backgroundColor = DirectionsPalette.paper
    self.routePanelView.layer.maskedCorners = [.layerMinXMinYCorner, .layerMaxXMinYCorner]

    [self.searchBarView, self.locateButton, self.statusBannerView, self.resultsSheetView]
      .forEach { Self.applyShadow(to: $0) }
    self.cardsStackView.arrangedSubviews.forEach { Self.applyShadow(to: $0) }

    self.routeSpinner.startAnimating()
    self.statusSpinner.stopAnimating()
  }

  /// 검색 결과 목록의 데이터 소스와 모양을 설정한다.
  private func configureTableView() {
    self.resultsTableView.dataSource = self
    self.resultsTableView.delegate = self
    self.resultsTableView.backgroundColor = .clear
    self.resultsTableView.rowHeight = UITableView.automaticDimension
    self.resultsTableView.estimatedRowHeight = 88
    self.resultsTableView.separatorStyle = .none
    self.resultsTableView.contentInset.bottom = 12
  }

  /// 뷰에 공통 그림자를 입힌다.
  ///
  /// - Parameter view: 그림자를 입힐 뷰.
  private static func applyShadow(to view: UIView) {
    view.layer.shadowColor = UIColor.black.cgColor
    view.layer.shadowOpacity = 0.12
    view.layer.shadowRadius = 8
    view.layer.shadowOffset = CGSize(width: 0, height: 2)
  }

  // MARK: Render

  /// ViewModel의 현재 상태를 지도와 화면 요소에 반영한다.
  private func render() {
    guard self.isViewLoaded else {
      return
    }
    if let target = self.viewModel.consumePendingCameraTarget() {
      self.mapDisplay.moveCamera(to: target, animated: self.hasNotifiedFirstAppearance)
    }
    self.mapDisplay.apply(self.makeMapContent())
    self.renderChrome()
    self.renderStatusBanner()
    self.renderResults()
    self.renderRoutePanel()
    self.fitRouteIfNeeded()
  }

  /// ViewModel 상태로 지도에 그릴 내용을 만든다.
  /// - Returns: 지도에 그릴 마커, 현재 위치, 경로.
  private func makeMapContent() -> MapContent {
    /// 선택된 장소 ID.
    let selectedID = self.viewModel.selectedPlaceID
    /// 지도에 표시할 마커 목록.
    let markers = self.viewModel.visiblePlaces.map {
      MapMarker(id: $0.id, coordinate: $0.coordinate, isSelected: $0.id == selectedID)
    }
    return MapContent(
      markers: markers,
      currentLocation: self.viewModel.userCoordinate,
      route: self.makeRoutePath()
    )
  }

  /// 길찾기 상태로 지도에 그릴 경로를 만든다.
  /// - Returns: 내 위치 보기에서도 유지할 경로다. 안내를 종료하면 nil이다.
  private func makeRoutePath() -> MapRoutePath? {
    switch self.viewModel.routeState {
    case .idle:
      return nil
    case let .loading(origin, destination):
      return MapRoutePath(origin: origin, destination: destination.coordinate, points: nil)
    case let .loaded(origin, destination, route):
      return MapRoutePath(
        origin: origin,
        destination: destination.coordinate,
        points: route.coordinates
      )
    case let .failed(origin, destination):
      return MapRoutePath(origin: origin, destination: destination.coordinate, points: nil)
    }
  }

  /// 지도가 화면에 나타나고 경로 응답을 받은 뒤 전체 범위를 한 번만 맞춘다.
  private func fitRouteIfNeeded() {
    guard self.isMapVisible, !self.viewModel.isLocationFocused else { return }
    switch self.viewModel.routeState {
    case .idle:
      self.fittedRouteKey = nil
    case .loading:
      self.fittedRouteKey = nil
    case let .failed(origin, destination):
      self.fitRoute(
        key: "pending-" + destination.id,
        origin: origin,
        place: destination,
        points: []
      )
    case let .loaded(origin, destination, route):
      self.fitRoute(
        key: "loaded-" + destination.id,
        origin: origin,
        place: destination,
        points: route.coordinates
      )
    }
  }

  /// 상단 안내와 하단 요약 사이에 경로를 맞추고 사용자가 조작한 지도는 유지한다.
  ///
  /// - Parameters:
  ///   - key: 표시 중인 경로를 구분할 값이다.
  ///   - origin: 도보 출발지다.
  ///   - place: 도보 목적지다.
  ///   - points: 구간별 경로 좌표다.
  private func fitRoute(key: String, origin: Coordinate, place: Place, points: [Coordinate]) {
    guard self.fittedRouteKey != key, self.view.window != nil,
      self.navigationController == nil || self.navigationController?.topViewController === self
    else { return }
    self.view.layoutIfNeeded()
    /// 헤더와 하단 패널의 배치가 끝난 뒤 확정된 지도 크기다.
    let size = self.mapContainerView.bounds.size
    guard size.width > 0, size.height > 0 else { return }
    /// 지도 좌표계에서 하단 패널이 차지하는 영역이다.
    let panel = self.routePanelView.convert(self.routePanelView.bounds, to: self.mapContainerView)
    /// 하단 패널의 높이와 출발 마커 간격을 합친 아래 여백(포인트)이다.
    let bottom = size.height - panel.minY + 32
    self.fittedRouteKey = key
    self.mapDisplay.fit(
      WalkingViewport(
        mode: .guidance,
        origin: origin,
        destination: place.coordinate,
        points: points,
        size: size,
        top: 64,
        bottom: bottom,
        side: 76
      )
    )
  }

  /// 검색창과 탐색 버튼, 경로 패널의 표시를 맞춘다.
  private func renderChrome() {
    /// 검색창과 탐색 버튼을 보여줄지 여부.
    let isChromeVisible = self.viewModel.isChromeVisible
    /// 길찾기 중인지 여부.
    let isRouteActive = self.viewModel.isRouteActive

    self.searchBarView.isHidden = !isChromeVisible
    self.searchBarPrompt.text = self.viewModel.lastRequest?.keyword ?? "지금, 어디서 뭐 할까?"
    self.regionButton.accessibilityValue = self.viewModel.region?.name
    self.regionButton.isHidden = !isChromeVisible
    self.cardsStackView.isHidden = !isChromeVisible || self.viewModel.isResultsSheetVisible

    self.directionsCard.isHidden = !isRouteActive
    self.guidanceMapTop.priority = isRouteActive ? UILayoutPriority(999) : .defaultLow
    self.routePanelView.isHidden = !isRouteActive
  }

  /// 검색 중, 결과 없음, 실패 배너를 표시한다.
  private func renderStatusBanner() {
    guard let banner = self.viewModel.statusBanner, self.viewModel.isChromeVisible else {
      self.statusBannerView.isHidden = true
      self.statusSpinner.stopAnimating()
      self.lastAnnouncedBanner = nil
      return
    }
    self.statusBannerView.isHidden = false
    self.statusRetryButton.isHidden = true
    self.statusSearchButton.isHidden = true
    self.statusConditionsButton.isHidden = true
    self.statusSpinner.stopAnimating()

    switch banner {
    case .loading:
      self.statusSpinner.startAnimating()
      self.statusLabel.text = "검색 중이에요"
    case let .empty(mode):
      self.statusSearchButton.isHidden = mode == .conditions
      self.statusConditionsButton.isHidden = mode != .conditions
      switch mode {
      case .keyword:
        self.statusSearchButton.setTitle("검색어 수정", for: .normal)
        self.statusLabel.text = "검색 결과가 없어요."
      case .conditions:
        self.statusLabel.text = "조건에 맞는 장소가 없어요."
      case .nearby:
        self.statusSearchButton.setTitle("장소 검색", for: .normal)
        self.statusLabel.text = "근처에 표시할 장소가 없어요."
      }
    case let .failed(message, hasPreviousResults):
      self.statusRetryButton.isHidden = false
      self.statusLabel.text = hasPreviousResults
        ? "검색 결과를 불러오지 못했어요. 이전 검색 결과를 보여드려요.\n\(message)"
        : "검색 결과를 불러오지 못했어요\n\(message)"
    }
    if banner != self.lastAnnouncedBanner {
      self.lastAnnouncedBanner = banner
      UIAccessibility.post(notification: .announcement, argument: self.statusLabel.text)
    }
  }

  /// 결과 목록과 시트의 표시 상태를 갱신한다.
  private func renderResults() {
    if self.viewModel.isRouteActive {
      self.setSheetVisible(false)
      return
    }

    /// 표시할 결과 장소 목록.
    let places = self.viewModel.places
    /// 선택된 장소 ID.
    let selectedID = self.viewModel.selectedPlaceID

    /// 행의 상세 종류와 저장 동작에 사용할 결과 모드다.
    let mode = self.viewModel.resultMode
    if places != self.renderedPlaces || mode != self.renderedResultMode {
      self.renderedPlaces = places
      self.renderedResultMode = mode
      self.renderedSelectedPlaceID = selectedID
      self.reloadResultRows()
    } else if selectedID != self.renderedSelectedPlaceID {
      self.updateSelection(from: self.renderedSelectedPlaceID, to: selectedID)
      self.renderedSelectedPlaceID = selectedID
    }

    if self.fittedRouteKey != nil && self.viewModel.isResultsSheetVisible {
      self.restoreScrollOffset()
    }
    self.sheetTitleLabel.text = self.viewModel.resultsTitle
    self.renderMoreRecommendations()
    self.sheetConditionsButton.isHidden = self.viewModel.resultMode != .conditions
    self.setSheetVisible(self.viewModel.isResultsSheetVisible)
  }

  /// 추천 결과에서만 다른 묶음으로 이동하는 버튼을 붙인다.
  private func renderMoreRecommendations() {
    guard self.viewModel.resultMode == .conditions else {
      self.resultsTableView.tableFooterView = nil
      return
    }
    self.moreRecommendationsButton.isEnabled = self.viewModel.canShowMoreRecommendations
    guard self.resultsTableView.tableFooterView !== self.moreRecommendationsButton else { return }
    self.moreRecommendationsButton.frame.size = CGSize(
      width: self.resultsTableView.bounds.width,
      height: 48
    )
    self.resultsTableView.tableFooterView = self.moreRecommendationsButton
  }

  /// 선택된 장소가 바뀌면 행 표시를 바꾸고 해당 행으로 스크롤한다.
  ///
  /// - Parameters:
  ///   - oldID: 이전에 선택돼 있던 장소 ID. 없으면 nil이다.
  ///   - newID: 새로 선택된 장소 ID. 없으면 nil이다.
  private func updateSelection(from oldID: String?, to newID: String?) {
    /// 선택 상태가 바뀐 장소 ID 목록.
    let changedIDs = [oldID, newID].compactMap { $0 }
    /// 선택 표시를 바꿀 행의 위치 목록.
    let indexPaths = changedIDs.compactMap { id in
      self.renderedPlaces.firstIndex { $0.id == id }.map { IndexPath(row: $0, section: 0) }
    }
    for indexPath in indexPaths {
      guard let cell = self.resultsTableView.cellForRow(at: indexPath) as? PlaceResultCell else {
        continue
      }
      cell.setMarkerSelected(self.renderedPlaces[indexPath.row].id == newID)
    }
    // 지도에서 마커를 선택하면 같은 장소 행으로 목록을 이동한다.
    if let newID = newID, let row = self.renderedPlaces.firstIndex(where: { $0.id == newID }) {
      self.resultsTableView.scrollToRow(
        at: IndexPath(row: row, section: 0),
        at: .middle,
        animated: true
      )
    }
  }

  /// 다른 화면에서 변경한 즐겨찾기 상태를 결과 행에 반영한다.
  private func refreshFavoriteRows() {
    self.savedFavorites = (try? self.coordinator?.loadFavorites()) ?? []
    guard !self.renderedPlaces.isEmpty else { return }
    self.reloadResultRows()
  }

  /// 목록이 새로 배치되는 동안 보관한 스크롤 위치를 덮어쓰지 않고 행을 갱신한다.
  private func reloadResultRows() {
    self.isRestoringScrollOffset = true
    self.resultsTableView.reloadData()
    self.restoreScrollOffset()
  }

  /// 선택한 장소의 즐겨찾기 상태를 바꾸고 결과를 안내한다.
  ///
  /// - Parameter place: 즐겨찾기에 추가하거나 삭제할 장소.
  private func toggleFavorite(_ place: Place) {
    do {
      guard let saved = try self.coordinator?.toggleFavorite(place) else { return }
      self.refreshFavoriteRows()
      self.favoriteToast.show(saved: saved, in: self.view)
    } catch {
      /// 저장소에서 변경에 실패했을 때 표시하는 안내다.
      let alert = UIAlertController(
        title: "즐겨찾기를 변경하지 못했어요",
        message: nil,
        preferredStyle: .alert
      )
      alert.addAction(UIAlertAction(title: "확인", style: .default))
      self.present(alert, animated: true)
    }
  }

  /// 결과 목록의 스크롤 위치를 ViewModel에 보관한 값으로 되돌린다.
  private func restoreScrollOffset() {
    self.isRestoringScrollOffset = true
    self.resultsTableView.layoutIfNeeded()
    /// 복원할 스크롤 위치.
    let offset = CGPoint(x: 0, y: self.viewModel.resultsScrollOffset)
    /// 스크롤할 수 있는 최대 위치.
    let maxOffset = max(
      self.resultsTableView.contentSize.height - self.resultsTableView.bounds.height
        + self.resultsTableView.adjustedContentInset.bottom,
      -self.resultsTableView.adjustedContentInset.top
    )
    /// 목록 상단까지 내릴 수 있는 최소 스크롤 위치다.
    let minOffset = -self.resultsTableView.adjustedContentInset.top
    self.resultsTableView.setContentOffset(
      CGPoint(x: 0, y: max(minOffset, min(offset.y, maxOffset))),
      animated: false
    )
    self.isRestoringScrollOffset = false
  }

  /// 결과 시트를 애니메이션과 함께 보이거나 숨긴다.
  ///
  /// - Parameter isVisible: 보이게 할지 여부.
  private func setSheetVisible(_ isVisible: Bool) {
    guard isVisible != self.isSheetShown else {
      return
    }
    self.isSheetShown = isVisible
    self.resultsSheetView.isUserInteractionEnabled = isVisible
    /// 시트를 숨길 때의 이동 변환.
    let hiddenTransform = CGAffineTransform(translationX: 0, y: Metric.sheetHiddenOffset)

    if isVisible {
      self.resultsSheetView.isHidden = false
      self.restoreScrollOffset()
      self.resultsSheetView.alpha = 0
      self.resultsSheetView.transform = hiddenTransform
    }
    UIView.animate(
      withDuration: Metric.animationDuration,
      delay: 0,
      options: [.beginFromCurrentState, .allowUserInteraction]
    ) {
      self.resultsSheetView.alpha = isVisible ? 1 : 0
      self.resultsSheetView.transform = isVisible ? .identity : hiddenTransform
    } completion: { _ in
      // 애니메이션이 끝나기 전에 상태가 바뀌었다면 최신 상태를 유지한다.
      if self.isSheetShown == isVisible {
        self.resultsSheetView.isHidden = !isVisible
      }
    }
  }

  /// 안내 중 헤더 높이를 유지하면서 현재 보행 동작이나 경로 상태를 표시한다.
  private func renderInstructions() {
    switch self.viewModel.routeState {
    case .idle:
      self.announcedStepIndex = nil
      return
    case let .loading(_, destination):
      self.showGuidanceStatus(destination, message: "경로를 찾고 있어요")
    case let .failed(_, destination):
      self.showGuidanceStatus(destination, message: "경로를 확인해 주세요")
    case let .loaded(_, destination, _):
      self.renderNextStep(to: destination)
    }
  }

  /// 방향을 안내할 수 없을 때 이전 화살표를 지우고 상태를 표시한다.
  ///
  /// - Parameters:
  ///   - destination: 현재 안내 중인 목적지다.
  ///   - message: 안내 헤더에 표시할 문구다.
  private func showGuidanceStatus(_ destination: Place, message: String) {
    self.announcedStepIndex = nil
    self.directionsHeader.text = "출발  →  \(destination.name) 도착"
    self.directionsIcon.image = UIImage(systemName: "mappin.circle.fill")
    self.directionsMessage.text = message
  }

  /// 현재 위치에서 다음 동작까지의 거리와 이동 방향을 표시한다.
  ///
  /// - Parameter destination: 현재 경로의 도착 장소다.
  private func renderNextStep(to destination: Place) {
    guard let progress = self.viewModel.progress else { return }
    if progress.hasArrived {
      self.showGuidanceStatus(destination, message: "목적지에 도착했어요!")
      return
    }
    guard !progress.isOffRoute, self.viewModel.trackingMessage == nil,
      let step = progress.upcoming.first else {
      /// 위치 확인 중에는 지나간 방향 안내를 남기지 않는다.
      let message = self.viewModel.trackingMessage
        ?? (progress.isOffRoute ? "경로에서 벗어났어요." : "목적지까지 이동하세요")
      self.showGuidanceStatus(destination, message: message)
      return
    }

    self.directionsHeader.text = "출발  →  \(destination.name) 도착"
    self.directionsMessage.text = step.title
    guard self.announcedStepIndex != step.index else { return }
    self.announcedStepIndex = step.index

    /// 안내 문구와 같은 방향을 나타내는 화살표 또는 목적지 표시다.
    let symbol: String
    switch step.direction {
    case .left: symbol = "arrow.turn.up.left"
    case .right: symbol = "arrow.turn.up.right"
    case .reverse: symbol = "arrow.uturn.down"
    case .straight: symbol = "arrow.up"
    case .destination: symbol = "flag.checkered"
    }
    /// 작은 화면에서도 방향을 구별하기 쉬운 굵은 아이콘이다.
    let configuration = UIImage.SymbolConfiguration(pointSize: 36, weight: .bold)
    self.directionsIcon.image = UIImage(systemName: symbol, withConfiguration: configuration)
    UIAccessibility.post(notification: .announcement, argument: step.title)
  }

  /// 지도 준비 전과 확대 단계의 양 끝에서 사용할 수 없는 버튼을 비활성화한다.
  private func renderRouteZoomButtons() {
    /// 실제 지도 엔진이 허용하는 확대 범위다.
    let range = self.mapDisplay.zoomRange
    /// 화면에 표시 중인 안내 지도의 확대 단계다.
    let level = self.viewModel.routeCamera?.zoomLevel
    self.routeZoomInButton.isEnabled = level.map { $0 < range.upperBound } ?? false
    self.routeZoomOutButton.isEnabled = level.map { $0 > range.lowerBound } ?? false
  }

  /// 길찾기 상태에 맞게 경로 패널의 문구와 버튼을 갱신한다.
  private func renderRoutePanel() {
    self.renderInstructions()
    if self.routeOverviewButton.isHidden != (self.viewModel.progress == nil) {
      self.routeOverviewButton.isHidden = self.viewModel.progress == nil
    }
    self.locateButton.isHidden = self.viewModel.isRouteActive
    self.routeControls.isHidden = self.viewModel.progress == nil
    /// 길찾기 미리보기와 동일한 색과 동작을 제공한다.
    let active = self.viewModel.isLocationFocused
    self.routeLocateButton.configuration?.baseForegroundColor = active ? .systemBlue : .black
    self.routeLocateButton.accessibilityLabel = "내 위치 보기"
    self.routeLocateButton.accessibilityValue = active ? "켬" : "끔"
    self.routeLocateButton.accessibilityHint = active ? "이전 경로로 돌아갑니다." : "현재 위치를 표시합니다."
    self.renderRouteZoomButtons()
    self.routeRetryButton.isHidden = true
    self.routeSpinner.stopAnimating()

    switch self.viewModel.routeState {
    case .idle:
      return
    case let .loading(_, destination):
      self.routeTitleLabel.text = "\(destination.name)까지"
      self.routeInfoLabel.text = "경로를 불러오는 중이에요"
      self.routeSpinner.startAnimating()
    case let .loaded(_, destination, route):
      self.routeTitleLabel.text = "\(destination.name)까지"
      guard let progress = self.viewModel.progress else { return }
      if progress.hasArrived {
        self.routeInfoLabel.text = "목적지에 도착했어요!"
        return
      }
      /// 총 거리와 예상 소요 시간은 진행률과 별도로 항상 표시한다.
      let total = [
        PlaceFormatters.distanceText(meters: route.distanceMeters),
        PlaceFormatters.walkingDurationText(seconds: route.expectedTravelTimeSeconds)
      ].joined(separator: " · ")
      /// 남은 거리를 기준으로 계산한 예상 도착 시각이다.
      let arrival = Date().addingTimeInterval(TimeInterval(progress.remainingSeconds))
      /// 남은 거리와 시간, 도착 시각을 한 줄로 요약한다.
      let summary = [
        PlaceFormatters.walkingDurationText(seconds: progress.remainingSeconds),
        PlaceFormatters.distanceText(meters: progress.remainingMeters),
        arrival.formatted(date: .omitted, time: .shortened) + " 도착 예정"
      ].joined(separator: " · ")
      /// 경로 이탈 또는 측정 오류가 있으면 마지막 추정값을 실시간 정보로 표시하지 않는다.
      let warning = self.viewModel.trackingMessage
        ?? (progress.isOffRoute ? "경로에서 벗어났어요." : nil)
      if let warning {
        self.routeInfoLabel.text = warning + "\n전체 경로 " + total
      } else {
        self.routeInfoLabel.text = "전체 " + total + "\n남은 " + summary
      }
    case let .failed(_, destination):
      self.routeTitleLabel.text = "\(destination.name)까지"
      self.routeInfoLabel.text = self.viewModel.routeFailureMessage ?? "경로를 불러오지 못했어요."
      self.routeRetryButton.isHidden = false
    }
  }

  /// 지도 인증 실패처럼 지도 자체의 문제를 지도 영역 가운데에 안내한다.
  private func showMapMessage(_ message: String) {
    if let label = self.mapMessageLabel {
      label.text = message
      return
    }
    /// 지도 오류를 보여줄 문구.
    let label = UILabel()
    label.translatesAutoresizingMaskIntoConstraints = false
    label.text = message
    label.numberOfLines = 0
    label.textAlignment = .center
    label.textColor = .secondaryLabel
    label.font = .preferredFont(forTextStyle: .footnote)
    label.adjustsFontForContentSizeCategory = true
    self.mapContainerView.addSubview(label)
    NSLayoutConstraint.activate(
      [
        label.centerYAnchor.constraint(equalTo: self.mapContainerView.centerYAnchor),
        label.leadingAnchor.constraint(
          equalTo: self.mapContainerView.leadingAnchor,
          constant: 32
        ),
        label.trailingAnchor.constraint(
          equalTo: self.mapContainerView.trailingAnchor,
          constant: -32
        )
      ]
    )
    self.mapMessageLabel = label
  }

  // MARK: App activity

  /// 앱 활성 상태가 바뀌면 지도 렌더링을 켜고 끄도록 구독한다.
  private func observeAppActivity() {
    guard self.activityObservers.isEmpty else {
      return
    }
    /// 알림을 주고받는 기본 알림 센터.
    let center = NotificationCenter.default
    /// 앱이 비활성화될 때 지도 렌더링을 멈추는 관찰자.
    let resign = center.addObserver(
      forName: UIApplication.willResignActiveNotification,
      object: nil,
      queue: .main
    ) { [weak self] _ in
      self?.viewModel.setMapActive(false)
      self?.mapDisplay.setActive(false)
    }
    /// 앱이 활성화될 때 지도 렌더링을 켜는 관찰자.
    let become = center.addObserver(
      forName: UIApplication.didBecomeActiveNotification,
      object: nil,
      queue: .main
    ) { [weak self] _ in
      self?.mapDisplay.setActive(true)
      self?.viewModel.setMapActive(true)
    }
    self.activityObservers = [resign, become]
  }

  /// 앱 활성 상태 구독을 해제한다.
  private func removeAppActivityObservers() {
    self.activityObservers.forEach { NotificationCenter.default.removeObserver($0) }
    self.activityObservers.removeAll()
  }
}

// MARK: - UITableViewDataSource

/// 결과 시트 목록에 장소 행을 공급한다.
extension MainMapViewController: UITableViewDataSource {
  /// 결과 목록의 행 수를 돌려준다.
  ///
  /// - Parameters:
  ///   - tableView: 이벤트가 발생한 테이블 뷰.
  ///   - section: 행 수를 구할 섹션 번호.
  /// - Returns: 표시할 장소 수.
  func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
    return self.renderedPlaces.count
  }

  /// 결과 목록의 행에 장소를 표시한다.
  ///
  /// - Parameters:
  ///   - tableView: 이벤트가 발생한 테이블 뷰.
  ///   - indexPath: 대상 행의 위치.
  /// - Returns: 장소를 표시한 행.
  func tableView(
    _ tableView: UITableView,
    cellForRowAt indexPath: IndexPath
  ) -> UITableViewCell {
    guard let cell = tableView.dequeueReusableCell(
      withIdentifier: PlaceResultCell.reuseIdentifier,
      for: indexPath
    ) as? PlaceResultCell else {
      return UITableViewCell()
    }
    /// 행에 표시할 장소.
    let place = self.renderedPlaces[indexPath.row]
    cell.configure(
      with: place,
      isSelected: place.id == self.viewModel.selectedPlaceID,
      isSaved: self.savedFavorites.contains { $0.includes(place) },
      onFavorite: { [weak self] in self?.toggleFavorite(place) }
    )
    return cell
  }
}

// MARK: - UITableViewDelegate

/// 결과 시트 목록의 선택과 스크롤 이벤트를 처리한다.
extension MainMapViewController: UITableViewDelegate {
  /// 선택한 장소의 상세 화면을 연다.
  ///
  /// - Parameters:
  ///   - tableView: 이벤트가 발생한 테이블 뷰.
  ///   - indexPath: 대상 행의 위치.
  func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
    tableView.deselectRow(at: indexPath, animated: true)
    self.coordinator?.openPlace(
      self.renderedPlaces[indexPath.row],
      mode: self.viewModel.resultMode ?? .keyword
    )
  }

  /// 결과 목록의 스크롤 위치를 ViewModel에 보관한다.
  ///
  /// - Parameter scrollView: 스크롤이 일어난 스크롤 뷰.
  func scrollViewDidScroll(_ scrollView: UIScrollView) {
    guard scrollView === self.resultsTableView, self.viewModel.isResultsSheetVisible,
      !self.isRestoringScrollOffset, !self.viewModel.isRouteActive else {
      return
    }
    self.viewModel.resultsScrollOffset = Double(scrollView.contentOffset.y)
  }
}

// MARK: - MapDisplayingDelegate

/// 지도에서 발생한 마커 탭, 빈 곳 탭, 카메라 이동 이벤트를 처리한다.
extension MainMapViewController: MapDisplayingDelegate {
  /// 손으로 지도를 움직이면 자동 따라가기를 해제한다.
  ///
  /// - Parameter map: 조작을 시작한 지도다.
  func mapDisplayWillMoveByUser(_ map: MapDisplaying) {
    self.viewModel.pauseFollowing()
  }

  /// 지도 준비가 끝나면 현재 상태를 다시 반영한다.
  ///
  /// - Parameter map: 이벤트를 보낸 지도 표시 객체.
  func mapDisplayDidBecomeReady(_ map: MapDisplaying) {
    self.render()
  }

  /// 마커와 같은 식별자를 가진 장소의 상세를 연다.
  ///
  /// - Parameters:
  ///   - map: 이벤트를 보낸 지도 표시 객체.
  ///   - id: 탭한 마커의 장소 ID.
  func mapDisplay(_ map: MapDisplaying, didTapMarkerWith id: String) {
    guard let place = self.viewModel.places.first(where: { $0.id == id }) else { return }
    self.coordinator?.openPlace(place, mode: self.viewModel.resultMode ?? .keyword)
  }

  /// 빈 지도 탭을 ViewModel의 상태 전환으로 전달한다.
  ///
  /// - Parameter map: 이벤트를 보낸 지도 표시 객체.
  func mapDisplayDidTapBlankArea(_ map: MapDisplaying) {
    self.viewModel.handleBlankMapTap()
  }

  /// 지도 이동이 멈추면 카메라를 ViewModel에 보관한다.
  ///
  /// - Parameters:
  ///   - map: 이벤트를 보낸 지도 표시 객체.
  ///   - camera: 지도 카메라.
  func mapDisplay(_ map: MapDisplaying, didStopMovingCameraTo camera: MapCamera) {
    self.viewModel.updateCamera(camera)
    self.renderRouteZoomButtons()
  }

  /// 지도 오류를 지도 영역에 안내한다.
  ///
  /// - Parameters:
  ///   - map: 이벤트를 보낸 지도 표시 객체.
  ///   - message: 사용자에게 보여줄 메시지.
  func mapDisplay(_ map: MapDisplaying, didFailWith message: String) {
    self.showMapMessage(message)
  }
}
