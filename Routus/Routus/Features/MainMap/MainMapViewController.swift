import UIKit

/// 메인 지도 화면. 입력을 ViewModel과 Coordinator에 전달하고 상태를 화면에 반영한다.
final class MainMapViewController: UIViewController {
  private enum Metric {
    static let sheetCornerRadius: CGFloat = 24
    static let animationDuration: TimeInterval = 0.25
    static let sheetHiddenOffset: CGFloat = 48
  }

  // MARK: Outlets - 지도와 탐색 요소

  @IBOutlet private weak var mapContainerView: UIView!
  @IBOutlet private weak var searchBarView: UIView!
  @IBOutlet private weak var regionButton: UIButton!
  @IBOutlet private weak var locateButton: UIButton!
  @IBOutlet private weak var cardsStackView: UIStackView!

  // MARK: Outlets - 검색 상태 안내

  @IBOutlet private weak var statusBannerView: UIView!
  @IBOutlet private weak var statusSpinner: UIActivityIndicatorView!
  @IBOutlet private weak var statusLabel: UILabel!
  @IBOutlet private weak var statusRetryButton: UIButton!

  // MARK: Outlets - 길찾기

  @IBOutlet private weak var routePanelView: UIView!
  @IBOutlet private weak var routeTitleLabel: UILabel!
  @IBOutlet private weak var routeInfoLabel: UILabel!
  @IBOutlet private weak var routeSpinner: UIActivityIndicatorView!
  @IBOutlet private weak var routeRetryButton: UIButton!
  @IBOutlet private weak var routeEndButton: UIButton!

  // MARK: Outlets - 결과 시트

  @IBOutlet private weak var resultsSheetView: UIView!
  @IBOutlet private weak var sheetTitleLabel: UILabel!
  @IBOutlet private weak var sheetCloseButton: UIButton!
  @IBOutlet private weak var resultsTableView: UITableView!

  // MARK: Outlets - 위치 권한 안내

  @IBOutlet private weak var dimView: UIView!
  @IBOutlet private weak var locationIntroCardView: UIView!

  // MARK: Dependencies

  var viewModel: MainMapViewModel!
  var mapDisplay: MapDisplaying!
  weak var coordinator: MainMapCoordinator?

  // MARK: State

  private var renderedPlaces: [Place] = []
  private var renderedSelectedPlaceID: String?
  private var isSheetShown = false
  private var isRestoringScrollOffset = false
  private var fittedRouteKey: String?
  private var hasNotifiedFirstAppearance = false
  private var activityObservers: [NSObjectProtocol] = []
  private var lastAnnouncedBanner: StatusBanner?
  private var mapMessageLabel: UILabel?

  // MARK: Lifecycle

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

  override func viewWillAppear(_ animated: Bool) {
    super.viewWillAppear(animated)
    self.navigationController?.setNavigationBarHidden(true, animated: animated)
    self.mapDisplay.setActive(true)
    self.observeAppActivity()
  }

  override func viewDidAppear(_ animated: Bool) {
    super.viewDidAppear(animated)
    guard !self.hasNotifiedFirstAppearance else {
      return
    }
    self.hasNotifiedFirstAppearance = true
    self.coordinator?.mapDidAppearFirstTime()
  }

  override func viewWillDisappear(_ animated: Bool) {
    super.viewWillDisappear(animated)
    self.mapDisplay.setActive(false)
    self.removeAppActivityObservers()
  }

  // MARK: Actions

  @IBAction private func searchBarDidTap(_ sender: UIButton) {
    self.coordinator?.showPlaceSearch()
  }

  @IBAction private func regionButtonDidTap(_ sender: UIButton) {
    self.coordinator?.showRegionSelection()
  }

  @IBAction private func locateButtonDidTap(_ sender: UIButton) {
    self.coordinator?.moveToCurrentLocation()
  }

  @IBAction private func aiRecommendDidTap(_ sender: UIButton) {
    self.coordinator?.showAIRoute()
  }

  @IBAction private func nearbyDidTap(_ sender: UIButton) {
    self.coordinator?.searchNearby()
  }

  @IBAction private func searchRetryDidTap(_ sender: UIButton) {
    self.viewModel.retrySearch()
  }

  @IBAction private func sheetCloseDidTap(_ sender: UIButton) {
    self.viewModel.closeSheet()
  }

  @IBAction private func routeRetryDidTap(_ sender: UIButton) {
    self.viewModel.retryWalkingRoute()
  }

  @IBAction private func routeEndDidTap(_ sender: UIButton) {
    self.viewModel.endWalkingRoute()
  }

  @IBAction private func allowLocationDidTap(_ sender: UIButton) {
    self.coordinator?.allowLocationFromIntro()
  }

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

  private func configureAppearance() {
    self.locateButton.setImage(UIImage(systemName: "location.fill"), for: .normal)
    self.locateButton.tintColor = .brandGreen
    self.sheetCloseButton.setImage(UIImage(systemName: "xmark"), for: .normal)
    self.sheetCloseButton.tintColor = .label

    var regionConfiguration = UIButton.Configuration.plain()
    regionConfiguration.image = UIImage(systemName: "mappin.and.ellipse")
    regionConfiguration.imagePadding = 6
    regionConfiguration.baseForegroundColor = .brandGreen
    regionConfiguration.contentInsets = NSDirectionalEdgeInsets(
      top: 6, leading: 12, bottom: 6, trailing: 12
    )
    regionConfiguration.title = Self.defaultRegionTitle
    regionConfiguration.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer {
      var attributes = $0
      attributes.font = UIFont.preferredFont(forTextStyle: .footnote)
      return attributes
    }
    self.regionButton.configuration = regionConfiguration

    self.resultsSheetView.layer.cornerRadius = Metric.sheetCornerRadius
    self.resultsSheetView.layer.maskedCorners = [.layerMinXMinYCorner, .layerMaxXMinYCorner]

    [self.searchBarView, self.regionButton, self.locateButton, self.statusBannerView,
     self.resultsSheetView, self.routePanelView].forEach { Self.applyShadow(to: $0) }
    self.cardsStackView.arrangedSubviews.forEach { Self.applyShadow(to: $0) }

    self.routeSpinner.startAnimating()
    self.statusSpinner.stopAnimating()
  }

  private func configureTableView() {
    self.resultsTableView.dataSource = self
    self.resultsTableView.delegate = self
    self.resultsTableView.backgroundColor = .clear
    self.resultsTableView.rowHeight = UITableView.automaticDimension
    self.resultsTableView.estimatedRowHeight = 88
    self.resultsTableView.separatorStyle = .none
    self.resultsTableView.contentInset.bottom = 12
  }

  private static let defaultRegionTitle = "지역 직접 선택"

  private static func applyShadow(to view: UIView) {
    view.layer.shadowColor = UIColor.black.cgColor
    view.layer.shadowOpacity = 0.12
    view.layer.shadowRadius = 8
    view.layer.shadowOffset = CGSize(width: 0, height: 2)
  }

  // MARK: Render

  private func render() {
    guard self.isViewLoaded else {
      return
    }
    if let target = self.viewModel.consumePendingCameraTarget() {
      self.mapDisplay.moveCamera(to: target, animated: self.hasNotifiedFirstAppearance)
    }
    self.mapDisplay.apply(self.makeMapContent())
    self.fitRouteIfNeeded()

    self.renderChrome()
    self.renderStatusBanner()
    self.renderResults()
    self.renderRoutePanel()
  }

  private func makeMapContent() -> MapContent {
    let selectedID = self.viewModel.selectedPlaceID
    let markers = self.viewModel.visiblePlaces.map {
      MapMarker(id: $0.id, coordinate: $0.coordinate, isSelected: $0.id == selectedID)
    }
    return MapContent(
      markers: markers,
      currentLocation: self.viewModel.userCoordinate,
      route: self.makeRoutePath()
    )
  }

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
    case let .failed(origin, destination, _):
      return MapRoutePath(origin: origin, destination: destination.coordinate, points: nil)
    }
  }

  /// 경로가 처음 표시될 때와 경로가 도착했을 때만 한 번씩 범위를 맞춘다.
  private func fitRouteIfNeeded() {
    switch self.viewModel.routeState {
    case .idle:
      self.fittedRouteKey = nil
    case let .loading(origin, destination), let .failed(origin, destination, _):
      self.fitRoute(
        key: "pending-\(destination.id)",
        coordinates: [origin, destination.coordinate]
      )
    case let .loaded(origin, destination, route):
      self.fitRoute(
        key: "loaded-\(destination.id)",
        coordinates: [origin, destination.coordinate] + route.coordinates
      )
    }
  }

  private func fitRoute(key: String, coordinates: [Coordinate]) {
    guard self.fittedRouteKey != key else {
      return
    }
    self.fittedRouteKey = key
    self.mapDisplay.fit(coordinates)
  }

  private func renderChrome() {
    let isChromeVisible = self.viewModel.isChromeVisible
    let isRouteActive = self.viewModel.isRouteActive

    self.searchBarView.isHidden = !isChromeVisible
    self.regionButton.isHidden = !isChromeVisible
    self.cardsStackView.isHidden = !isChromeVisible

    var configuration = self.regionButton.configuration
    configuration?.title = self.viewModel.region.map { "\($0.name) · 지역 변경" }
      ?? Self.defaultRegionTitle
    self.regionButton.configuration = configuration
    self.regionButton.accessibilityValue = self.viewModel.region?.name

    self.routePanelView.isHidden = !isRouteActive
  }

  private func renderStatusBanner() {
    guard let banner = self.viewModel.statusBanner, self.viewModel.isChromeVisible else {
      self.statusBannerView.isHidden = true
      self.statusSpinner.stopAnimating()
      self.lastAnnouncedBanner = nil
      return
    }
    self.statusBannerView.isHidden = false
    self.statusRetryButton.isHidden = true
    self.statusSpinner.stopAnimating()

    switch banner {
    case .loading:
      self.statusSpinner.startAnimating()
      self.statusLabel.text = "검색 중이에요"
    case let .empty(mode):
      self.statusLabel.text = mode == .nearby
        ? "근처에 표시할 장소가 없어요. 장소 검색을 이용해 보세요."
        : "검색 결과가 없어요. 다른 검색어로 다시 찾아보세요."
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

  private func renderResults() {
    let places = self.viewModel.places
    let selectedID = self.viewModel.selectedPlaceID

    if places != self.renderedPlaces {
      self.renderedPlaces = places
      self.renderedSelectedPlaceID = selectedID
      self.resultsTableView.reloadData()
      self.restoreScrollOffset()
    } else if selectedID != self.renderedSelectedPlaceID {
      self.updateSelection(from: self.renderedSelectedPlaceID, to: selectedID)
      self.renderedSelectedPlaceID = selectedID
    }

    self.sheetTitleLabel.text = self.viewModel.resultsTitle
    self.setSheetVisible(self.viewModel.isResultsSheetVisible)
  }

  private func updateSelection(from oldID: String?, to newID: String?) {
    let changedIDs = [oldID, newID].compactMap { $0 }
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

  private func restoreScrollOffset() {
    self.isRestoringScrollOffset = true
    self.resultsTableView.layoutIfNeeded()
    let offset = CGPoint(x: 0, y: self.viewModel.resultsScrollOffset)
    let maxOffset = max(
      self.resultsTableView.contentSize.height - self.resultsTableView.bounds.height, 0
    )
    self.resultsTableView.setContentOffset(
      CGPoint(x: 0, y: min(offset.y, maxOffset)),
      animated: false
    )
    self.isRestoringScrollOffset = false
  }

  private func setSheetVisible(_ isVisible: Bool) {
    guard isVisible != self.isSheetShown else {
      return
    }
    self.isSheetShown = isVisible
    let hiddenTransform = CGAffineTransform(translationX: 0, y: Metric.sheetHiddenOffset)

    if isVisible {
      self.resultsSheetView.isHidden = false
      self.resultsSheetView.alpha = 0
      self.resultsSheetView.transform = hiddenTransform
    }
    UIView.animate(withDuration: Metric.animationDuration, animations: {
      self.resultsSheetView.alpha = isVisible ? 1 : 0
      self.resultsSheetView.transform = isVisible ? .identity : hiddenTransform
    }, completion: { _ in
      // 애니메이션이 끝나기 전에 상태가 바뀌었다면 최신 상태를 유지한다.
      if self.isSheetShown == isVisible {
        self.resultsSheetView.isHidden = !isVisible
      }
    })
  }

  private func renderRoutePanel() {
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
      self.routeInfoLabel.text = [
        PlaceFormatters.walkingDurationText(seconds: route.expectedTravelTimeSeconds),
        PlaceFormatters.distanceText(meters: route.distanceMeters)
      ].joined(separator: " · ")
    case let .failed(_, destination, message):
      self.routeTitleLabel.text = "\(destination.name)까지"
      self.routeInfoLabel.text = "경로를 불러오지 못했어요. \(message)"
      self.routeRetryButton.isHidden = false
    }
  }

  /// 지도 인증 실패처럼 지도 자체의 문제를 지도 영역 가운데에 안내한다.
  private func showMapMessage(_ message: String) {
    if let label = self.mapMessageLabel {
      label.text = message
      return
    }
    let label = UILabel()
    label.translatesAutoresizingMaskIntoConstraints = false
    label.text = message
    label.numberOfLines = 0
    label.textAlignment = .center
    label.textColor = .secondaryLabel
    label.font = .preferredFont(forTextStyle: .footnote)
    label.adjustsFontForContentSizeCategory = true
    self.mapContainerView.addSubview(label)
    NSLayoutConstraint.activate([
      label.centerYAnchor.constraint(equalTo: self.mapContainerView.centerYAnchor),
      label.leadingAnchor.constraint(equalTo: self.mapContainerView.leadingAnchor, constant: 32),
      label.trailingAnchor.constraint(equalTo: self.mapContainerView.trailingAnchor, constant: -32)
    ])
    self.mapMessageLabel = label
  }

  // MARK: App activity

  private func observeAppActivity() {
    guard self.activityObservers.isEmpty else {
      return
    }
    let center = NotificationCenter.default
    let resign = center.addObserver(
      forName: UIApplication.willResignActiveNotification,
      object: nil,
      queue: .main
    ) { [weak self] _ in
      self?.mapDisplay.setActive(false)
    }
    let become = center.addObserver(
      forName: UIApplication.didBecomeActiveNotification,
      object: nil,
      queue: .main
    ) { [weak self] _ in
      self?.mapDisplay.setActive(true)
    }
    self.activityObservers = [resign, become]
  }

  private func removeAppActivityObservers() {
    self.activityObservers.forEach { NotificationCenter.default.removeObserver($0) }
    self.activityObservers.removeAll()
  }
}

// MARK: - UITableViewDataSource

extension MainMapViewController: UITableViewDataSource {
  func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
    return self.renderedPlaces.count
  }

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
    let place = self.renderedPlaces[indexPath.row]
    cell.configure(with: place, isSelected: place.id == self.viewModel.selectedPlaceID)
    return cell
  }
}

// MARK: - UITableViewDelegate

extension MainMapViewController: UITableViewDelegate {
  func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
    tableView.deselectRow(at: indexPath, animated: true)
    self.coordinator?.showPlaceDetail(self.renderedPlaces[indexPath.row])
  }

  func scrollViewDidScroll(_ scrollView: UIScrollView) {
    guard scrollView === self.resultsTableView, !self.isRestoringScrollOffset else {
      return
    }
    self.viewModel.resultsScrollOffset = Double(scrollView.contentOffset.y)
  }
}

// MARK: - MapDisplayingDelegate

extension MainMapViewController: MapDisplayingDelegate {
  func mapDisplayDidBecomeReady(_ map: MapDisplaying) {
    self.render()
  }

  func mapDisplay(_ map: MapDisplaying, didTapMarkerWith id: String) {
    guard let place = self.viewModel.places.first(where: { $0.id == id }) else {
      return
    }
    // 처음 탭하면 선택하고, 선택된 마커를 다시 탭하면 상세를 연다.
    if self.viewModel.selectedPlaceID == id {
      self.coordinator?.showPlaceDetail(place)
    } else {
      self.viewModel.selectPlace(id: id)
    }
  }

  func mapDisplayDidTapBlankArea(_ map: MapDisplaying) {
    self.viewModel.handleBlankMapTap()
  }

  func mapDisplay(_ map: MapDisplaying, didStopMovingCameraTo camera: MapCamera) {
    self.viewModel.updateCamera(camera)
  }

  func mapDisplay(_ map: MapDisplaying, didFailWith message: String) {
    self.showMapMessage(message)
  }
}
