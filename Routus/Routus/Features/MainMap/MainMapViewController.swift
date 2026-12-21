import UIKit

/// 메인 지도 화면. 입력을 ViewModel과 Coordinator에 전달하고 상태를 화면에 반영한다.
final class MainMapViewController: UIViewController {
  /// 화면 배치와 애니메이션에 쓰는 수치 상수를 모아 둔다.
  private enum Metric {
    /// 화면 요소가 나타나고 사라지는 애니메이션 시간이며 단위는 초다.
    static let animationDuration: TimeInterval = 0.25
  }

  #if DEBUG
  /// 도보 안내의 측정과 기록을 제어하는 개발용 패널이다.
  private var walkingDebugPanel: WalkingDebugViewController?
  #endif

  #if DEBUG && targetEnvironment(simulator)
  /// 안내 화면에서 모의 위치 점의 방향을 확인하는 고정 각도(라디안)다.
  private static let simulatedHeading: Double? = {
    guard
      let value = ProcessInfo.processInfo.environment["ROUTUS_SIMULATED_HEADING_DEGREES"],
      let degrees = Double(value),
      (0..<360).contains(degrees)
    else {
      return nil
    }

    return degrees * .pi / 180
  }()
  #endif

  // MARK: Outlets - 지도와 탐색 요소

  /// 카카오맵을 붙이는 영역이다.
  @IBOutlet private weak var mapContainerView: UIView!
  /// 진행 중인 활동과 종료·알림 시각을 표시하는 버튼이다.
  @IBOutlet private weak var activityCard: UIButton!
  /// 장소 검색 화면으로 이동하는 검색창이다.
  @IBOutlet private weak var searchBarView: UIView!
  /// 지도 상단에 검색어 또는 장소 검색 안내를 표시한다.
  @IBOutlet private weak var searchBarPrompt: UILabel!
  /// AI 추천과 가까운 곳 카드를 담은 스택이다.
  @IBOutlet private weak var cardsStackView: UIStackView!

  // MARK: Outlets - 검색 상태 안내

  /// 검색 중, 결과 없음, 실패를 알리는 배너다.
  @IBOutlet private weak var statusBannerView: UIView!
  /// 대기 중 다음 추천에 사용할 활동을 선택한다.
  @IBOutlet private weak var waitActivityButton: UIButton!
  /// 추천 대기 중 이전 지도로 돌아가는 버튼이다.
  @IBOutlet private weak var waitCancelButton: UIButton!
  /// 검색 진행과 빈 결과, 오류에 맞는 탐험가를 표시한다.
  @IBOutlet private weak var statusExplorer: ExplorerStatusImageView!
  /// 현재 상태에서 사용할 수 있는 버튼을 묶어 표시한다.
  @IBOutlet private weak var statusActions: UIStackView!
  /// 지도 위에 검색 상태와 대기 안내를 표시한다.
  @IBOutlet private weak var statusLabel: UILabel!
  /// 실패하거나 도보 평가가 끝나지 않은 요청을 다시 시도한다.
  @IBOutlet private weak var statusRetryButton: UIButton!

  /// 0건 안내에서 장소 검색 화면을 여는 버튼이다.
  @IBOutlet private weak var statusSearchButton: UIButton!
  /// 추천 0건 안내에서 조건을 수정하는 버튼이다.
  @IBOutlet private weak var statusConditionsButton: UIButton!

  // MARK: Outlets - 길찾기

  /// 탐색과 안내에서 공유하는 지도 조작 버튼 묶음이다.
  @IBOutlet private weak var mapControls: UIStackView!
  /// 지도 조작 버튼 묶음의 너비다.
  @IBOutlet private weak var controlsWidth: NSLayoutConstraint!
  /// 안내 패널 위에 버튼을 배치하는 제약이다.
  @IBOutlet private weak var guidanceControlsBottom: NSLayoutConstraint!
  /// 지도 하단이나 검색 결과 시트 위에 버튼을 배치하는 제약이다.
  @IBOutlet private weak var browseControlsBottom: NSLayoutConstraint!
  /// 탐색과 안내에서 지도 중심을 현재 위치로 이동하는 버튼이다.
  @IBOutlet private weak var locateButton: UIButton!
  /// 지도를 한 단계 확대하는 버튼이다.
  @IBOutlet private weak var zoomInButton: UIButton!
  /// 지도를 한 단계 축소하는 버튼이다.
  @IBOutlet private weak var zoomOutButton: UIButton!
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

  // MARK: Outlets - 위치 권한 안내

  /// 위치 권한 안내 뒤에 깔리는 어두운 배경이다.
  @IBOutlet private weak var dimView: UIView!
  /// 첫 실행 위치 권한 안내 카드다.
  @IBOutlet private weak var locationIntroCardView: UIView!

  // MARK: Dependencies

  /// 화면 상태를 관리하는 ViewModel. Coordinator가 전달한다.
  var viewModel: MainMapViewModel!
  /// 지도를 그리는 객체. Coordinator가 전달한다.
  var mapDisplay: MapDisplaying!
  /// 화면 전환을 맡는 Coordinator다.
  weak var coordinator: MainMapCoordinator?
  /// 지도 탭 없이 시작한 안내를 마치고 길찾기 화면으로 돌아가는 동작이다.
  var onEndGuidance: (() -> Void)?

  // MARK: State

  /// 화면 읽기 기능으로 직전에 알린 안내 지점의 순번이다.
  private var announcedStepIndex: Int?
  /// 지도 화면 전환이 끝나 실제 지도 크기로 경로를 맞출 수 있는 상태다.
  private var isMapVisible = false
  /// 지도 범위를 이미 맞춘 경로를 구분하는 키다.
  private var fittedRouteKey: String?
  /// 첫 표시를 Coordinator에 알렸는지 나타낸다.
  private var hasNotifiedFirstAppearance = false
  /// 앱 활성 상태 알림 관찰자 목록이다.
  private var activityObservers: [NSObjectProtocol] = []
  /// VoiceOver로 마지막에 안내한 상태 배너다.
  private var lastAnnouncedBanner: StatusBanner?
  // MARK: Lifecycle

  /// 화면이 메모리에 로드된 뒤 초기 설정을 한다.
  override func viewDidLoad() {
    super.viewDidLoad()
    self.definesPresentationContext = true
    self.configureAppearance()
    #if DEBUG
    /// 배포 빌드에는 포함되지 않는 검증용 화면이다.
    let storyboard = UIStoryboard(name: "WalkingDebug", bundle: nil)
    /// 측정값과 기록 제어만 담당하는 자식 화면이다.
    let panel = storyboard.instantiateInitialViewController() as? WalkingDebugViewController
    self.walkingDebugPanel = panel
    self.walkingDebugPanel?.attach(to: self, below: self.directionsCard)
    #endif

    self.mapDisplay.delegate = self
    self.mapDisplay.attach(to: self.mapContainerView)
    if self.viewModel.routeCamera == nil {
      self.mapDisplay.moveCamera(to: self.viewModel.camera, animated: false)
    }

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
    self.updateGuidanceTabBar()
    // 안내 중에는 화면 전환이 끝난 뒤 앱 활성 상태에 맞춰 렌더링을 동기화한다.
    if !self.viewModel.isRouteActive {
      self.mapDisplay.setActive(true)
    }
    self.observeAppActivity()
  }

  /// 화면이 나타난 직후에 필요한 동작을 시작한다.
  ///
  /// - Parameter animated: 애니메이션을 적용할지 여부.
  override func viewDidAppear(_ animated: Bool) {
    super.viewDidAppear(animated)
    self.isMapVisible = true
    self.updateGuidanceTabBar()
    if self.viewModel.isRouteActive {
      self.mapDisplay.setActive(UIApplication.shared.applicationState == .active)
    }
    self.viewModel.setMapActive(UIApplication.shared.applicationState == .active)
    self.fitRouteIfNeeded()
    self.refreshActivity()
    self.coordinator?.syncSearchResults()
    self.coordinator?.openPendingActivity()
    self.coordinator?.activities?.restoreIfNeeded()
    guard !self.hasNotifiedFirstAppearance else { return }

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
      guard let self else { return }

      self.fittedRouteKey = nil
      self.fitRouteIfNeeded()
    }
  }

  /// 검색 결과 시트와 겹치지 않게 지도 버튼의 위치와 배열을 맞춘다.
  override func viewWillLayoutSubviews() {
    super.viewWillLayoutSubviews()
    /// 시트가 덮는 높이에서 하단 안전 영역을 제외한 거리(포인트)다.
    var overlap: CGFloat = 0
    if self.viewModel.isResultsSheetVisible {
      /// 시트와 지도가 공유하는 화면 영역이다.
      let container: UIView = self.view.window ?? self.view
      /// 중간 높이 시트가 차지하는 높이(포인트)다.
      let height = BottomSheetTransition.mediumHeight(in: container)
      overlap = max(0, height - self.view.safeAreaInsets.bottom)
    }

    /// 세로 공간이 좁은 탐색 화면에서는 버튼을 한 줄로 놓는다.
    let horizontal = !self.viewModel.isRouteActive
      && self.traitCollection.verticalSizeClass == .compact

    self.browseControlsBottom.constant = -(horizontal ? 4 : 12) - overlap

    /// 버튼 세 개와 사이 간격 두 개를 포함한 너비(포인트)다.
    let width: CGFloat = horizontal ? 44 * 3 + 8 * 2 : 44
    if self.controlsWidth.constant != width {
      self.controlsWidth.constant = width
      self.mapControls.axis = horizontal ? .horizontal : .vertical
    }
  }

  /// 좁은 화면에서 지도 버튼이 검색창이나 추천 대기 배너를 가리지 않게 한다.
  override func viewDidLayoutSubviews() {
    super.viewDidLayoutSubviews()
    guard !self.viewModel.isRouteActive else { return }

    self.mapControls.isHidden = [self.searchBarView, self.statusBannerView]
      .compactMap { $0 }
      .contains { banner in
        !banner.isHidden && self.mapControls.bounds.intersects(
          self.mapControls.convert(banner.bounds, from: banner)
        )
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
      self.coordinator?.preparePlaceSearch(search, selectingRegion: sender as? Bool == true)
    case let conditions as QuickSearchConditionsViewController:
      self.coordinator?.prepareRecommendationConditions(
        conditions,
        editing: sender as? Bool == true
      )
    case let recommendation as RecommendationDetailViewController:
      guard let place = sender as? Place else { return }

      self.coordinator?.prepareRecommendationDetail(recommendation, place: place)
    case let detail as PlaceDetailViewController:
      /// 결과 목록이나 지도 마커에서 선택한 장소다.
      guard let place = sender as? Place else { return }

      self.coordinator?.preparePlaceDetail(detail, place: place)
    default:
      break
    }
  }

  /// 검색 결과 시트가 닫힌 뒤 장소 검색 세그웨이를 실행한다.
  ///
  /// - Parameter selectingRegion: 검색 결과를 지역 후보로만 제한할지 여부다.
  func showPlaceSearch(selectingRegion: Bool) {
    self.performSegue(withIdentifier: "ShowPlaceSearch", sender: selectingRegion)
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

  /// 스토리보드에서 추천 조건 화면으로 전환한다.
  ///
  /// - Parameter editing: 기존 결과의 조건을 편집하는지 나타낸다.
  func showRecommendationConditions(editing: Bool) {
    self.performSegue(withIdentifier: "ShowRecommendationConditions", sender: editing)
  }

  /// 지도 검색창이나 0건 화면에서 검색 입력을 시작한다.
  ///
  /// - Parameter sender: 장소 검색 버튼.
  @IBAction private func searchDidTap(_ sender: UIButton) {
    self.coordinator?.openPlaceSearch()
  }

  /// 지도나 0건 화면에서 추천 조건을 연다.
  ///
  /// - Parameter sender: 추천 조건 버튼.
  @IBAction private func conditionsDidTap(_ sender: UIButton) {
    self.coordinator?.openRecommendationConditions(editing: sender === self.statusConditionsButton)
  }

  /// 현재 위치로 이동하고 탐색 화면에서만 검색 기준도 갱신한다.
  ///
  /// - Parameter sender: 동작을 일으킨 버튼.
  @IBAction private func locateButtonDidTap(_ sender: UIButton) {
    if self.viewModel.isRouteActive {
      self.viewModel.centerOnGuidanceLocation()
    } else {
      self.coordinator?.returnToUserLocation()
    }
  }

  /// 지도에서 누른 버튼에 따라 한 단계 확대하거나 축소한다.
  ///
  /// - Parameter sender: 확대 또는 축소 버튼이다.
  @IBAction private func zoomDidTap(_ sender: UIButton) {
    /// 확대는 한 단계 증가하고 축소는 한 단계 감소한다.
    let delta = sender === self.zoomInButton ? 1 : -1
    self.viewModel.zoomMap(by: delta, within: self.mapDisplay.zoomRange)
  }

  /// 장소 검색과 AI 추천에 사용하는 기준점에서 가까운 곳을 검색한다.
  ///
  /// - Parameter sender: 동작을 일으킨 버튼.
  @IBAction private func nearbyDidTap(_ sender: UIButton) {
    self.coordinator?.searchNearby()
  }

  /// 추천 대기 중 위치 확인과 요청을 모두 취소한다.
  ///
  /// - Parameter sender: 대기 배너의 복귀 버튼이다.
  @IBAction private func cancelRecommendationDidTap(_ sender: UIButton) {
    self.coordinator?.cancelRecommendation()
  }

  /// 실패한 검색을 같은 입력으로 다시 시도한다.
  ///
  /// - Parameter sender: 동작을 일으킨 버튼.
  @IBAction private func searchRetryDidTap(_ sender: UIButton) {
    self.viewModel.retrySearch()
  }

  /// 출발지와 도착지를 포함한 경로 전체를 다시 표시한다.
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
    self.coordinator?.openPendingActivity()
  }

  /// 위치 권한 안내에서 계속을 눌러 시스템 권한 요청으로 이동한다.
  ///
  /// - Parameter sender: 위치 권한 안내 카드의 계속 버튼.
  @IBAction private func locationIntroContinueButtonDidTap(_ sender: UIButton) {
    self.coordinator?.continueFromLocationIntro()
  }

  // MARK: Public

  /// 첫 실행 위치 접근 안내(S1-1)를 지도 위에 표시하거나 닫는다.
  ///
  /// 카드가 열려 있는 동안 지도 터치를 막고 VoiceOver 탐색 범위를 카드 안으로 제한한다.
  ///
  /// - Parameters:
  ///   - isVisible: 안내 카드를 표시할지 여부.
  ///   - completion: 카드 닫기 애니메이션이 끝난 뒤 실행할 동작.
  func setLocationIntroVisible(_ isVisible: Bool, completion: (() -> Void)? = nil) {
    guard self.isViewLoaded else { return }

    self.locationIntroCardView.isUserInteractionEnabled = isVisible
    if isVisible {
      self.dimView.isUserInteractionEnabled = true
      self.dimView.isHidden = false
      self.locationIntroCardView.isHidden = false
      self.locationIntroCardView.accessibilityViewIsModal = true
    }

    UIView.animate(
      withDuration: Metric.animationDuration,
      delay: 0,
      options: [.beginFromCurrentState],
      animations: {
        self.dimView.alpha = isVisible ? 1 : 0
        self.locationIntroCardView.alpha = isVisible ? 1 : 0
      },
      completion: { [weak self] finished in
        guard finished, !isVisible else { return }

        self?.dimView.isHidden = true
        self?.dimView.isUserInteractionEnabled = false
        self?.locationIntroCardView.isHidden = true
        self?.locationIntroCardView.accessibilityViewIsModal = false
        completion?()
      }
    )

    if isVisible {
      UIAccessibility.post(notification: .screenChanged, argument: self.locationIntroCardView)
    }
  }

  // MARK: Configure

  /// 지도 버튼과 결과 시트, 화면 하단에 붙는 도보 안내 패널의 모양을 설정한다.
  private func configureAppearance() {
    self.mapControls.arrangedSubviews.forEach { Self.applyShadow(to: $0) }
    for button in [self.zoomInButton, self.zoomOutButton] {
      button?.configuration?.preferredSymbolConfigurationForImage = UIImage.SymbolConfiguration(
        pointSize: 17,
        weight: .semibold
      )
    }
    self.directionsHeight.constant = self.view.bounds.height >= 700 ? 128 : 96
    self.directionsMessage.adjustsFontSizeToFitWidth = true
    self.directionsHeader.adjustsFontSizeToFitWidth = true
    self.directionsIcon.isAccessibilityElement = false
    self.routePanelView.backgroundColor = DirectionsPalette.paper
    self.routePanelView.layer.maskedCorners = [.layerMinXMinYCorner, .layerMaxXMinYCorner]

    [self.searchBarView, self.statusBannerView]
      .forEach { Self.applyShadow(to: $0) }
    self.cardsStackView.arrangedSubviews.forEach { Self.applyShadow(to: $0) }

    self.routeSpinner.startAnimating()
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
    guard self.isViewLoaded else { return }

    if let target = self.viewModel.consumePendingCameraTarget() {
      self.mapDisplay.moveCamera(to: target, animated: self.hasNotifiedFirstAppearance)
    }
    self.mapDisplay.apply(self.makeMapContent())
    self.renderChrome()
    self.renderStatusBanner()
    self.coordinator?.syncSearchResults()
    self.renderRoutePanel()
    #if DEBUG
    self.walkingDebugPanel?.render()
    #endif
    self.fitRouteIfNeeded()
  }

  /// ViewModel 상태로 카테고리별 장소 핀과 지도에 표시할 내용을 만든다.
  ///
  /// - Returns: 지도에 그릴 마커, 현재 위치, 경로.
  private func makeMapContent() -> MapContent {
    /// 선택된 장소 ID다.
    let selectedID = self.viewModel.selectedPlaceID

    /// 지도에 표시할 마커 목록이다.
    let markers = self.viewModel.visiblePlaces.map { place in
      MapMarker(
        place: place,
        isSelected: place.id == selectedID
      )
    }

    return MapContent(
      markers: markers,
      currentLocation: self.viewModel.userCoordinate,
      heading: self.displayedGuidanceHeading,
      route: self.viewModel.routeState.mapPath
    )
  }

  /// 안내에서 표시할 기기 방향이다. 디버그 시뮬레이터에는 명시한 모의 방향을 쓴다.
  private var displayedGuidanceHeading: Double? {
    #if DEBUG && targetEnvironment(simulator)
    if self.viewModel.progress?.hasArrived == false, let heading = Self.simulatedHeading {
      return heading
    }
    #endif
    return self.viewModel.guidanceHeading
  }

  /// 미리보기 지도를 이어받고 같은 경로라면 카메라 이동과 최초 자동 확대를 건너뛴다.
  ///
  /// - Parameters:
  ///   - editor: 안내를 시작한 길찾기 화면이다.
  ///   - currentLocation: 안내 직전에 확인한 기기 위치다.
  ///   - destination: 안내할 장소다.
  ///   - route: 미리보기에서 재사용하거나 활동 일정 검증에서 새로 조회한 경로다.
  func startGuidance(
    from editor: WalkingDirectionsViewController,
    currentLocation: Coordinate,
    destination: Place,
    route: WalkingRoute?
  ) {
    guard
      let route
    else {
      self.viewModel.beginWalkingRoute(origin: currentLocation, destination: destination)
      return
    }

    /// 미리보기에서 이미 표시 중인 지도와 안내에 사용할 출발점이다.
    let preview = editor.guidanceMap(from: currentLocation, to: destination)
    self.mapDisplay?.delegate = nil
    self.mapDisplay?.setActive(false)
    self.mapDisplay = preview.display
    self.mapDisplay.delegate = self
    if self.isViewLoaded {
      self.mapContainerView.subviews.forEach { $0.removeFromSuperview() }
      self.mapDisplay.attach(to: self.mapContainerView)
    }

    self.fittedRouteKey = preview.camera == nil ? nil : "loaded-" + destination.id
    self.viewModel.beginWalkingRoute(
      origin: preview.origin,
      destination: destination,
      preview: route,
      currentLocation: currentLocation,
      previewCamera: preview.camera
    )
  }

  /// 지도가 화면에 나타나고 경로 응답을 받은 뒤 전체 범위를 한 번만 맞춘다.
  private func fitRouteIfNeeded() {
    guard self.isMapVisible else { return }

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
    guard
      self.fittedRouteKey != key,
      self.view.window != nil,
      self.navigationController == nil || self.navigationController?.topViewController === self
    else {
      return
    }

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

  /// 안내 중에는 하단 탭 바를 숨기고 탐색으로 돌아오면 안전 영역을 복원한다.
  private func updateGuidanceTabBar() {
    guard
      let tabs = self.tabBarController,
      tabs.selectedViewController === self.navigationController,
      self.navigationController?.topViewController === self
    else {
      return
    }

    /// 경로를 조회하거나 다시 시도하는 동안에도 안내 화면을 유지한다.
    let hidden = self.viewModel.isRouteActive
    guard tabs.isTabBarHidden != hidden else { return }

    tabs.setTabBarHidden(hidden, animated: false)
    tabs.view.layoutIfNeeded()
  }

  /// 활성 실행이 있는 탐색 화면에만 진행 카드를 노출한다.
  func refreshActivity() {
    guard self.isViewLoaded, self.activityCard != nil else { return }
    guard
      self.viewModel.isChromeVisible,
      !self.viewModel.isRouteActive,
      self.viewModel.statusBanner == nil,
      self.viewModel.waitStage == nil,
      let active = self.coordinator?.activities?.model.store.activeExecution()
    else {
      self.activityCard.isHidden = true
      return
    }

    self.activityCard.isHidden = false
    self.activityCard.configuration?.image = UIImage(systemName: "chevron.forward")
    self.activityCard.configuration?.imagePlacement = .trailing
    self.activityCard.configuration?.imagePadding = 8
    self.activityCard.configuration?.title = active.placeName + " · " + active.activityName
    /// 카드와 VoiceOver가 동일한 종료 예정과 알림 상태를 읽는다.
    let progress = active.progressText
    self.activityCard.configuration?.subtitle = progress
    self.activityCard.configuration?.titleLineBreakMode = .byTruncatingTail
    self.activityCard.configuration?.subtitleLineBreakMode = .byWordWrapping
    self.activityCard.accessibilityLabel = [
      active.placeName,
      active.activityName,
      progress
    ].joined(separator: ", ")
    self.activityCard.accessibilityHint = "알림 변경, 길찾기, 활동 완료 또는 취소"
  }

  /// 진행 중인 실행의 관리 메뉴를 연다.
  @IBAction private func manageActivity() {
    self.coordinator?.activities?.showMenu()
  }

  /// 검색창과 탐색 버튼, 경로 패널의 표시를 맞춘다.
  private func renderChrome() {
    /// 검색창과 탐색 버튼을 보여줄지 나타낸다.
    let isChromeVisible = self.viewModel.isChromeVisible
    /// 길찾기 중인지 나타낸다.
    let isRouteActive = self.viewModel.isRouteActive

    if self.isMapVisible {
      self.updateGuidanceTabBar()
    }
    self.searchBarView.isHidden = !isChromeVisible
    self.refreshActivity()

    /// 다음 검색에 적용할 지역을 검색창에 표시한다.
    let scope = self.viewModel.region?.name
      ?? (self.viewModel.userCoordinate == nil ? nil : "내 위치")

    /// 사용자가 마지막으로 입력한 일반 장소 검색어다.
    let keyword = self.viewModel.lastRequest?.keyword
    self.searchBarPrompt.text = if let scope {
      keyword.map { "\(scope) · \($0)" } ?? "\(scope) 기준"
    } else {
      keyword ?? "지금, 어디서 뭐 할까?"
    }
    self.cardsStackView.isHidden = !isChromeVisible || self.viewModel.isResultsSheetVisible
      || self.viewModel.waitStage != nil

    /// 하단 카드가 없으면 안전 영역이나 결과 시트를 기준으로 정렬한다.
    let usesBottom = !isRouteActive && self.cardsStackView.isHidden
    self.browseControlsBottom.priority = usesBottom ? UILayoutPriority(999) : .defaultLow
    self.guidanceControlsBottom.priority = isRouteActive ? UILayoutPriority(999) : .defaultLow

    self.directionsCard.isHidden = !isRouteActive
    self.guidanceMapTop.priority = isRouteActive ? UILayoutPriority(999) : .defaultLow
    self.routePanelView.isHidden = !isRouteActive
  }

  /// 검색 중, 결과 없음, 실패 배너를 표시한다.
  private func renderStatusBanner() {
    guard
      let banner = self.viewModel.statusBanner,
      self.viewModel.isChromeVisible
    else {
      self.statusBannerView.isHidden = true
      self.statusExplorer.display(nil)
      self.lastAnnouncedBanner = nil
      return
    }

    self.statusBannerView.isHidden = false
    self.waitActivityButton.isHidden = true
    self.waitCancelButton.isHidden = true
    self.statusRetryButton.isHidden = true
    self.statusSearchButton.isHidden = true
    self.statusConditionsButton.isHidden = true

    /// 결과 시트가 같은 상태를 표시하는 경우 지도에서는 그림을 생략한다.
    let illustration: ExplorerStatusImageView.State?

    switch banner {
    case .loading:
      illustration = .searching
      self.statusLabel.text = "주변을 살펴보고 있어요"
    case let .recommendationWait(stage):
      illustration = stage == .submitted ? nil : .searching
      self.waitCancelButton.isHidden = false
      self.waitCancelButton.setTitle(stage == .delayed ? "취소" : "뒤로", for: .normal)
      switch stage {
      case .submitted:
        self.statusLabel.text = self.recommendationScope
      case .searching:
        self.statusLabel.text = self.recommendationScope + "\n활동을 찾고 있어요"
      case .conversion:
        self.renderWaitActivity()
      case .delayed:
        self.statusLabel.text = self.recommendationScope + "\n추천에 시간이 조금 더 걸려요"
      }
    case let .empty(mode):
      illustration = .empty
      self.statusSearchButton.isHidden = mode == .conditions
      self.statusConditionsButton.isHidden = mode != .conditions
      switch mode {
      case .keyword:
        self.statusSearchButton.setTitle("다시 검색", for: .normal)
        self.statusLabel.text = "검색 결과가 없어요."
      case .conditions:
        self.statusLabel.text = "조건에 맞는 장소가 없어요."
      case .nearby:
        self.statusSearchButton.setTitle("장소 검색", for: .normal)
        self.statusLabel.text = "근처에 표시할 장소가 없어요."
      }
    case .expiredRecommendation:
      illustration = nil
      self.statusConditionsButton.isHidden = false
      self.statusLabel.text = "추천 시간이 지났어요. 남은 시간을 다시 선택해 주세요."
    case .walkingEvaluationIncomplete:
      illustration = .failure
      self.statusRetryButton.isHidden = false
      self.statusConditionsButton.isHidden = false
      self.statusLabel.text = "확인한 장소 중에는 조건에 맞는 곳이 없어요."
    case let .walkingRouteUnavailable(hasPreviousResults):
      illustration = .failure
      self.statusRetryButton.isHidden = false
      self.statusLabel.text = hasPreviousResults
        ? "도보 시간을 확인하지 못했어요. 이전 검색 결과를 보여드려요."
        : "도보 시간을 확인하지 못했어요."
    case let .failed(message, hasPreviousResults):
      illustration = .failure
      self.statusRetryButton.isHidden = false
      self.statusLabel.text = hasPreviousResults
        ? "검색 결과를 불러오지 못했어요. 이전 검색 결과를 보여드려요.\n\(message)"
        : "검색 결과를 불러오지 못했어요\n\(message)"
    }

    self.statusExplorer.display(self.viewModel.isResultsSheetVisible ? nil : illustration)
    self.statusActions.isHidden = self.statusActions.arrangedSubviews.allSatisfy { $0.isHidden }

    if banner != self.lastAnnouncedBanner {
      self.lastAnnouncedBanner = banner
      UIAccessibility.post(notification: .announcement, argument: self.statusLabel.text)
    }
  }

  /// 대기 3초부터 같은 마감의 재요청, 동의, 월간 기록에 맞는 안내 하나를 표시한다.
  private func renderWaitActivity() {
    if self.viewModel.isRepeatRecommendationWait {
      self.statusLabel.text = self.recommendationScope + "\n도보 시간을 빼고 현장에서 쓸 시간을 확인해 보세요."
      return
    }
    guard
      let store = try? FileActivityStore.shared.get(),
      store.usesPreferences
    else {
      self.statusLabel.text = self.recommendationScope + "\n하루 30분씩 30일이면 15시간이에요."
      return
    }

    /// 이번 달 완료한 활동 수다.
    let count = store.monthlySummary(containing: Date()).completedCount
    if count > 0 {
      self.statusLabel.text = self.recommendationScope + "\n이번 달에 활동을 \(count)회 완료했어요."
      return
    }
    self.statusLabel.text = self.recommendationScope + "\n다음에는 어떤 활동을 하고 싶나요?"
    self.waitActivityButton.isHidden = false
    self.waitActivityButton.showsMenuAsPrimaryAction = true

    /// 조건 화면과 동일한 활동 코드를 사용하는 선택지다.
    let choices: [(RecommendationCriteria.Activity, String)] = [
      (.rest, "휴식"), (.date, "데이트"), (.solo, "혼자"), (.culture, "문화"), (.walk, "산책"), (.food, "먹거리")
    ]

    self.waitActivityButton.menu = UIMenu(children: choices.map { activity, title in
      UIAction(title: title, state: store.pendingActivity == activity ? .on : .off) {
        [weak self, weak store] _ in
        guard
          let self,
          let store,
          store.usesPreferences,
          self.viewModel.waitStage == .conversion
        else {
          return
        }

        store.pendingActivity = activity
        self.renderWaitActivity()
      }
    })
  }

  /// 대기 지도에 현재 요청의 기준 지역과 적용한 시간·예산을 표시한다.
  private var recommendationScope: String {
    /// 사용자가 제출한 기존 추천 조건이다.
    let criteria = self.viewModel.recommendationCriteria
    /// 선택한 분 단위 조건을 그대로 안내한다.
    let time = criteria.time.map { "\($0.minutes)분" } ?? "시간 미지정"
    /// 한 사람이 쓸 수 있는 금액 상한을 표시한다.
    let budget = criteria.budget.map { "\($0.maximum.formatted())원 이하" } ?? "예산 제한 없음"
    return [self.viewModel.region?.name ?? "내 위치", time, budget].joined(separator: " · ")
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
    guard
      !progress.isOffRoute,
      self.viewModel.trackingMessage == nil,
      let step = progress.upcoming.first
    else {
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

    /// 작은 화면에서도 방향을 구별하기 쉬운 굵은 아이콘이다.
    let configuration = UIImage.SymbolConfiguration(pointSize: 36, weight: .bold)
    self.directionsIcon.image = UIImage(
      systemName: step.direction.symbolName,
      withConfiguration: configuration
    )
    UIAccessibility.post(notification: .announcement, argument: step.title)
  }

  /// 지도 준비 전과 확대 단계의 양 끝에서 사용할 수 없는 버튼을 비활성화한다.
  private func renderZoomButtons() {
    /// 실제 지도 엔진이 허용하는 확대 범위다.
    let range = self.mapDisplay.zoomRange

    /// 현재 지도 모드에서 사용하는 확대 단계다.
    let level = self.viewModel.isRouteActive
      ? self.viewModel.routeCamera?.zoomLevel
      : self.viewModel.camera.zoomLevel

    /// 지도 준비 전에는 유효한 확대 범위가 없다.
    let ready = range.lowerBound < range.upperBound
    self.zoomInButton.isEnabled = ready && (level.map { $0 < range.upperBound } ?? false)
    self.zoomOutButton.isEnabled = ready && (level.map { $0 > range.lowerBound } ?? false)
  }

  /// 길찾기 상태에 맞게 경로 패널의 문구와 버튼을 갱신한다.
  private func renderRoutePanel() {
    self.renderInstructions()
    if self.routeOverviewButton.isHidden != (self.viewModel.progress == nil) {
      self.routeOverviewButton.isHidden = self.viewModel.progress == nil
    }
    /// 안내 중에는 경로가 준비된 뒤에만 조작을 허용한다.
    let guiding = self.viewModel.isRouteActive
    if guiding {
      self.mapControls.isHidden = self.viewModel.progress == nil
    } else {
      self.view.setNeedsLayout()
    }

    self.locateButton.accessibilityHint = guiding
      ? "지도 중심을 현재 위치로 옮깁니다."
      : "지도와 검색 기준을 현재 위치로 바꿉니다."
    self.renderZoomButtons()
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

  // MARK: App activity

  /// 앱 활성 상태가 바뀌면 지도 렌더링을 켜고 끄도록 구독한다.
  private func observeAppActivity() {
    guard self.activityObservers.isEmpty else { return }

    /// 알림을 주고받는 기본 알림 센터다.
    let center = NotificationCenter.default

    /// 앱이 비활성화될 때 지도 렌더링을 멈추는 관찰자다.
    let resign = center.addObserver(
      forName: UIApplication.willResignActiveNotification,
      object: nil,
      queue: .main
    ) { [weak self] _ in
      MainActor.assumeIsolated {
        self?.viewModel.setMapActive(false)
        self?.mapDisplay.setActive(false)
      }
    }

    /// 앱이 활성화될 때 지도 렌더링을 켜는 관찰자다.
    let become = center.addObserver(
      forName: UIApplication.didBecomeActiveNotification,
      object: nil,
      queue: .main
    ) { [weak self] _ in
      MainActor.assumeIsolated {
        self?.mapDisplay.setActive(true)
        self?.viewModel.setMapActive(true)
        self?.viewModel.removeExpiredRecommendations()
        self?.refreshActivity()
        self?.coordinator?.openPendingActivity()
      }
    }

    self.activityObservers = [resign, become]
  }

  /// 앱 활성 상태 구독을 해제한다.
  private func removeAppActivityObservers() {
    self.activityObservers.forEach { NotificationCenter.default.removeObserver($0) }
    self.activityObservers.removeAll()
  }
}

// MARK: - MapDisplayingDelegate

/// 지도에서 발생한 마커 탭, 빈 곳 탭, 카메라 이동 이벤트를 처리한다.
extension MainMapViewController: MapDisplayingDelegate {
  /// 직접 이동한 지도 위치는 이동 완료 시 반영한다.
  ///
  /// - Parameter map: 조작을 시작한 지도다.
  func mapDisplayWillMoveByUser(_ map: MapDisplaying) {}

  /// 지도 준비가 끝나면 현재 상태를 다시 반영한다.
  ///
  /// - Parameter map: 이벤트를 보낸 지도 표시 객체.
  func mapDisplayDidBecomeReady(_ map: MapDisplaying) {
    guard self.mapDisplay === map else { return }

    MapRetryPrompt.dismiss(in: self.mapContainerView)
    self.render()
  }

  /// 마커와 같은 식별자를 가진 장소의 상세를 연다.
  ///
  /// - Parameters:
  ///   - map: 이벤트를 보낸 지도 표시 객체.
  ///   - id: 탭한 마커의 장소 ID.
  func mapDisplay(_ map: MapDisplaying, didTapMarkerWith id: String) {
    guard let place = self.viewModel.visiblePlaces.first(where: { $0.id == id }) else { return }

    self.coordinator?.openPlace(place, mode: self.viewModel.resultMode ?? .keyword)
  }

  /// 빈 지도 탭을 ViewModel의 상태 전환으로 전달한다.
  ///
  /// - Parameter map: 이벤트를 보낸 지도 표시 객체.
  func mapDisplayDidTapBlankArea(_ map: MapDisplaying) {
    if let coordinator = self.coordinator {
      coordinator.handleBlankMapTap()
    } else {
      self.viewModel.handleBlankMapTap()
    }
  }

  /// 지도 이동이 멈추면 카메라를 ViewModel에 보관한다.
  ///
  /// - Parameters:
  ///   - map: 이벤트를 보낸 지도 표시 객체.
  ///   - camera: 지도 카메라.
  func mapDisplay(_ map: MapDisplaying, didStopMovingCameraTo camera: MapCamera) {
    self.viewModel.updateCamera(camera)
    self.renderZoomButtons()
  }

  /// 지도 오류를 지도 영역에 안내한다.
  ///
  /// - Parameters:
  ///   - map: 이벤트를 보낸 지도 표시 객체.
  ///   - message: 사용자에게 보여줄 메시지.
  func mapDisplay(_ map: MapDisplaying, didFailWith message: String) {
    guard self.mapDisplay === map else { return }

    MapRetryPrompt.show(message, in: self.mapContainerView) { [weak self, weak map] in
      guard let self, let map, self.mapDisplay === map else { return }

      map.attach(to: self.mapContainerView)
    }
  }
}

/// 지도 상단에 표시된 요소 아래에 결과 안내를 배치한다.
extension MainMapViewController: ResultBannerPositioning {
  /// 검색창과 진행 중인 활동 카드, 상태 안내 중 가장 아래에 보이는 뷰다.
  var resultBannerReferenceView: UIView? {
    guard self.viewIfLoaded?.window != nil else { return nil }

    self.view.layoutIfNeeded()
    return [self.searchBarView, self.activityCard, self.statusBannerView]
      .compactMap { $0 }
      .filter { !$0.isHidden }
      .max { $0.frame.maxY < $1.frame.maxY }
  }
}
