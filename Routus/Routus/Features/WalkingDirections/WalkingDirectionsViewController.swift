import UIKit

/// 카카오맵에서 출발지와 도착지를 교환하고 이동 수단별 경로를 확인합니다.
final class WalkingDirectionsViewController: UIViewController {
  /// 미리보기와 조회 중에 뒤로가기 버튼 옆에 표시할 화면 제목이다.
  @IBOutlet private weak var directionsTitle: UILabel!
  /// 길찾기 미리보기에서 이전 화면으로 돌아가는 버튼이다.
  @IBOutlet private weak var previewBackButton: UIButton!
  /// 대중교통 목록을 닫고 지도로 돌아가는 버튼이다.
  @IBOutlet private weak var transitBackButton: UIButton!
  /// 지도 전체를 덮는 대중교통 후보 목록이다.
  @IBOutlet private weak var transitList: TransitRouteListView!
  /// 선택한 경로에서 다시 목록으로 돌아가는 버튼이다.
  @IBOutlet private weak var transitPicker: UIButton!
  /// 화면 전환 시 선택 효과가 남지 않도록 일반 버튼으로 구성한 이동 수단 탭이다.
  @IBOutlet private weak var transportControl: UIStackView!
  /// 출발지와 도착지 주소를 담는 카드입니다.
  @IBOutlet private weak var addressCard: UIView!
  /// 출발지와 도착지를 맞바꾸는 버튼이다.
  @IBOutlet private weak var swapButton: UIButton!
  /// 현재 위치나 교환한 출발지를 표시합니다.
  @IBOutlet private weak var originLabel: UILabel!
  /// 상세 화면에서 선택하거나 교환한 도착지를 표시합니다.
  @IBOutlet private weak var destinationLabel: UILabel!

  /// 지도 준비와 모든 이동 수단의 경로 조회에 사용하는 공통 진행 표시기다.
  @IBOutlet private weak var loadingSpinner: UIActivityIndicatorView!
  /// 대중교통 후보가 없을 때 지도 대신 보여 주는 도보 전환 안내다.
  @IBOutlet private weak var transitEmptyView: UIStackView!
  /// 지도와 함께 표시하거나 숨기는 위치 및 확대 조작 영역이다.
  @IBOutlet private weak var mapControls: UIStackView!
  /// 카카오맵을 배경에 표시하는 영역입니다.
  @IBOutlet private weak var mapView: UIView!
  /// 경로 상세와 안내 시작 버튼을 담는 하단 영역입니다.
  @IBOutlet private weak var routePanel: UIView!

  /// 경로를 유지하며 지도 중심을 현재 위치로 옮긴다.
  @IBOutlet private weak var locateButton: UIButton!
  /// 지도를 한 단계 확대하는 버튼입니다.
  @IBOutlet private weak var zoomInButton: UIButton!
  /// 지도를 한 단계 축소하는 버튼입니다.
  @IBOutlet private weak var zoomOutButton: UIButton!

  /// 경로 상세를 여는 버튼입니다.
  @IBOutlet private weak var detailsButton: UIButton!
  /// 도보 안내 시작을 요청하는 버튼입니다.
  @IBOutlet private weak var startButton: UIButton!

  /// 진행 중인 활동의 목적지에서만 일정 변경을 확인한다.
  weak var activities: ActivityNavigationCoordinator?
  /// 현재 출발지와 목적지, 재사용할 수 있는 경로를 지도에 전달한다.
  var onStartGuidance: ((Coordinate, Place, WalkingRoute?) -> Void)?
  /// 상세에서 확보해 첫 주소와 경로 조회에만 사용할 출발 좌표다.
  var initialOrigin: Coordinate?

  // MARK: - 지도와 입력 상태

  /// 출발지와 목적지를 조회하는 화면 상태입니다.
  private var viewModel: WalkingDirectionsViewModel!
  /// 지도 이동과 경로 표시를 담당합니다.
  private var map: MapDisplaying!
  /// 사용자가 마지막으로 조정한 지도의 중심과 확대 단계입니다.
  private var camera = MapCamera.default
  /// 지도에 표시할 현재 위치와 경로입니다.
  private var content = MapContent()
  /// 화면에 처음 진입할 때만 전체 경로를 자동으로 조회합니다.
  private var needsInitialRoute = true
  /// 지도 준비 이벤트가 먼저 와도 진행 중인 경로 조회나 대중교통 화면을 유지한다.
  private var surface = Surface.loading
  /// 지도 엔진의 초기 준비가 끝날 때까지 지도와 조작 버튼을 가린다.
  private var isMapLoading = true
  /// 첫 화면 전환 도중 발생한 오류는 화면이 나타난 뒤 한 번만 알린다.
  private var initialAlert: UIAlertController?
  /// 입력 변경이나 화면 이탈 시 취소할 요청입니다.
  private var request: Task<Void, Never>?
  /// 경로 조회 중 누른 안내 시작을 같은 요청의 성공 시점까지 보류한다.
  private var startAfterPreview = false
  /// 출발지 교환과 독립적으로 진행하는 현재 위치 주소 조회입니다.
  private var addressTask: Task<Void, Never>?

  /// 도착지 주소를 출발지와 독립적으로 확인하는 작업이다.
  private var destinationAddressTask: Task<Void, Never>?

  /// 단독 실행에서 출발·도착 교환 등으로 목적지가 바뀌었는지 나타낸다.
  var hasSelectedDestination: Bool {
    self.viewModel.selectedEndpoints?.destination.place != nil
      && self.viewModel.selectedEndpoints?.destination.place != self.viewModel.destination
  }

  /// 단독으로 연 화면에서 사용할 초기 도착 주소입니다.
  var destinationAddress: String?

  /// 상세에서 두 지점을 확인한 경우 지도 생성 전에 도보 경로 조회를 시작한다.
  ///
  /// - Parameters:
  ///   - dependencies: 지도와 검색, 위치 및 경로 서비스입니다.
  ///   - destination: 상세에서 선택한 장소입니다.
  ///   - preview: 전환 전에 조회를 시작했다면 그 요청을 이어받는다.
  ///   - map: 상세에서 준비한 지도이며 없는 경우 새 지도를 생성한다.
  func configure(
    dependencies: AppDependencies,
    destination: Place?,
    preview: WalkingRoutePreview = WalkingRoutePreview(),
    map: MapDisplaying? = nil
  ) {
    self.viewModel = WalkingDirectionsViewModel(
      dependencies: dependencies,
      destination: destination,
      preview: preview
    )
    if preview.entry == nil, let origin = self.initialOrigin, let destination {
      self.viewModel.preview.prepare(
        WalkingRouteEntry(origin: origin, destination: destination),
        using: self.viewModel.routeService
      )
    }
    self.map = map ?? dependencies.makeMapDisplay()
  }

  /// 같은 경로를 이어받을 때만 기존 출발 핀과 지도 범위를 유지한다.
  ///
  /// - Parameters:
  ///   - origin: 안내 직전에 확인한 기기 위치다.
  ///   - destination: 실제 안내가 시작될 목적지다.
  /// - Returns: 안내 지도와 출발점이며 새 경로라면 카메라를 다시 맞춘다.
  func guidanceMap(
    from origin: Coordinate,
    to destination: Place
  ) -> (display: MapDisplaying, camera: MapCamera?, origin: Coordinate) {
    guard
      let start = self.content.route?.origin,
      self.viewModel.preview.reusableRoute(from: origin, to: destination) != nil
    else {
      return (self.map, nil, origin)
    }

    return (self.map, self.camera, start)
  }

  /// 입력 화면에서 하단 탭을 숨깁니다.
  override func awakeFromNib() {
    super.awakeFromNib()
    self.hidesBottomBarWhenPushed = true
  }

  /// 처음 한 번만 주소를 채우고 지도와 조작 버튼을 준비합니다.
  override func viewDidLoad() {
    super.viewDidLoad()
    if self.viewModel == nil {
      self.configure(dependencies: AppDependencies(), destination: nil)
    }
    self.styleScreen()
    self.transitList.onSelect = { [weak self] index in
      self?.selectTransitRoute(at: index)
    }
    self.loadingSpinner.color = DirectionsPalette.textGreen
    self.transitEmptyView.tintColor = DirectionsPalette.textGreen
    self.transitPicker.tintColor = DirectionsPalette.textGreen
    self.transitPicker.configuration?.titleLineBreakMode = .byWordWrapping
    self.transitPicker.configuration?.titleAlignment = .center
    self.transportControl.backgroundColor = .tertiarySystemFill
    self.transportControl.layer.cornerRadius = 18
    self.renderTransportButtons()
    self.startButton.isEnabled = self.canStartGuidance
    self.originLabel.text = WalkingDirectionsViewModel.currentLocation
    self.destinationLabel.text = self.viewModel.destination == nil
      ? self.destinationAddress : self.viewModel.destinationText
    self.showSurface(.loading)
    self.map.delegate = self
    self.map.attach(to: self.mapView)
    self.renderZoomButtons()
  }

  /// 지도 렌더링을 재개하고 화면 이탈로 중단된 경로 조회만 다시 시작한다.
  ///
  /// - Parameter animated: 화면 전환에 애니메이션을 적용할지 나타냅니다.
  override func viewWillAppear(_ animated: Bool) {
    super.viewWillAppear(animated)
    self.navigationController?.setNavigationBarHidden(true, animated: animated)
    if self.needsInitialRoute {
      if self.initialOrigin != nil, self.viewModel.destination != nil {
        self.prepareInitialPreview()
      }
    } else {
      if self.map.delegate !== self {
        self.map.delegate = self
        self.map.attach(to: self.mapView)
        self.map.apply(self.content)
      }
      self.resumeMap()
      if self.surface == .loading, self.request == nil {
        self.loadRoute(showDetails: false, origin: self.content.route?.origin)
      }
    }
    NotificationCenter.default.addObserver(
      self,
      selector: #selector(self.pauseMap),
      name: UIApplication.willResignActiveNotification,
      object: nil
    )
    NotificationCenter.default.addObserver(
      self,
      selector: #selector(self.resumeMap),
      name: UIApplication.didBecomeActiveNotification,
      object: nil
    )
  }

  /// 첫 레이아웃에서 지도 범위를 맞추고 재사용한 경로는 즉시 표시한다.
  ///
  /// - Parameter animated: 화면 전환에 애니메이션을 적용하는지 나타낸다.
  override func viewIsAppearing(_ animated: Bool) {
    super.viewIsAppearing(animated)
    guard self.needsInitialRoute, self.content.route != nil else { return }

    self.needsInitialRoute = false
    self.showOverview()
    if self.surface == .loading, self.content.route?.points != nil {
      self.showSurface(.map)
    }
  }

  /// 추가 위치 확인이나 장소 선택이 필요한 경우 화면이 열린 뒤 조회한다.
  ///
  /// - Parameter animated: 화면 전환에 애니메이션을 적용했는지 나타낸다.
  override func viewDidAppear(_ animated: Bool) {
    super.viewDidAppear(animated)
    if self.needsInitialRoute {
      self.needsInitialRoute = false
      self.prepareInitialPreview()
    }
    if let alert = self.initialAlert {
      self.initialAlert = nil
      self.present(alert, animated: true)
    }
  }

  /// 첫 화면을 열기 전에 양쪽 핀을 준비하고 재사용할 경로가 없으면 조회를 이어간다.
  private func prepareInitialPreview() {
    /// 최초 경로와 출발지 주소에 사용할 동일한 좌표다.
    let origin = self.initialOrigin
    self.initialOrigin = nil
    self.viewModel.prepareInitialEndpoints(origin: origin)
    if let origin, let place = self.viewModel.destination {
      self.content.currentLocation = origin
      self.content.route = MapRoutePath(
        origin: origin,
        destination: place.coordinate,
        points: self.viewModel.preview.route?.coordinates
      )
      self.map.apply(self.content)
    } else {
      if let place = self.viewModel.destination {
        self.camera.center = place.coordinate
        self.content.markers = [MapMarker(place: place, isSelected: true)]
      }
      self.map.moveCamera(to: self.camera, animated: false)
      self.map.apply(self.content)
    }
    if self.viewModel.preview.route == nil, self.destinationLabel.text?.isEmpty == false {
      self.loadRoute(showDetails: false, origin: origin)
    } else if self.content.route == nil {
      self.showSurface(.map)
    }
    self.fillCurrentAddress(origin: origin)
    self.resumeMap()
  }

  /// 화면을 떠날 때 조회와 지도 그리기를 중단합니다.
  ///
  /// - Parameter animated: 화면 전환에 애니메이션을 적용할지 나타냅니다.
  override func viewWillDisappear(_ animated: Bool) {
    super.viewWillDisappear(animated)
    self.initialAlert = nil
    self.addressTask?.cancel()
    self.destinationAddressTask?.cancel()
    self.viewModel.preview.cancelPreparation()
    self.cancelRequest()
    self.pauseMap()
    NotificationCenter.default.removeObserver(
      self,
      name: UIApplication.willResignActiveNotification,
      object: nil
    )
    NotificationCenter.default.removeObserver(
      self,
      name: UIApplication.didBecomeActiveNotification,
      object: nil
    )
  }

  /// 앱이 비활성 상태가 되면 지도 그리기를 멈춥니다.
  @objc private func pauseMap() {
    guard self.map.delegate === self else { return }

    self.map.setActive(false)
  }

  /// 앱이 활성화되면 지도를 다시 그립니다.
  @objc private func resumeMap() {
    guard self.map.delegate === self else { return }

    self.map.setActive(true)
  }

  // MARK: - 화면 구성

  /// 주소 카드와 경로 패널, 지도 조작 버튼의 모양을 설정합니다.
  private func styleScreen() {
    self.view.backgroundColor = DirectionsPalette.surface

    /// 미리보기와 목록에서 동일하게 사용하는 원형 뒤로가기 버튼 설정이다.
    var back = self.previewBackButton.configuration ?? .glass()
    back.image = UIImage(systemName: "chevron.backward")
    back.preferredSymbolConfigurationForImage = UIImage.SymbolConfiguration(
      pointSize: 18,
      weight: .semibold
    )
    back.baseForegroundColor = .label
    back.cornerStyle = .capsule
    back.contentInsets = .zero
    self.previewBackButton.configuration = back
    self.transitBackButton.configuration = back

    self.swapButton.configuration?.baseForegroundColor = DirectionsPalette.textGreen
    self.addressCard.backgroundColor = DirectionsPalette.surface
    self.addressCard.layer.cornerRadius = 14
    self.addressCard.layer.borderWidth = 1
    self.addressCard.layer.borderColor = UIColor.separator.cgColor
    self.routePanel.backgroundColor = DirectionsPalette.paper
    self.routePanel.layer.cornerRadius = 24
    self.routePanel.layer.maskedCorners = [.layerMinXMinYCorner, .layerMaxXMinYCorner]

    self.locateButton.accessibilityHint = "지도 중심을 현재 위치로 옮깁니다."
    for button in [self.zoomInButton, self.zoomOutButton] {
      button?.configuration?.preferredSymbolConfigurationForImage = UIImage.SymbolConfiguration(
        pointSize: 17,
        weight: .semibold
      )
    }

    /// 경로 상세 버튼의 제목과 테두리 설정입니다.
    var details = UIButton.Configuration.bordered()
    details.title = "경로 상세"
    details.titleLineBreakMode = .byTruncatingTail
    details.cornerStyle = .large
    details.baseForegroundColor = DirectionsPalette.textGreen
    details.background.strokeColor = DirectionsPalette.textGreen
    details.background.strokeWidth = 1
    self.detailsButton.configuration = details
    self.detailsButton.titleLabel?.adjustsFontSizeToFitWidth = true
    self.detailsButton.titleLabel?.minimumScaleFactor = 0.8
  }

  // MARK: - 화면 입력

  /// 길찾기를 연 상세 화면으로 돌아가거나 단독으로 표시한 화면을 닫는다.
  @IBAction private func goBack() {
    if let navigationController = self.navigationController,
      navigationController.viewControllers.first !== self {
      navigationController.popViewController(animated: true)
    } else {
      self.dismiss(animated: true)
    }
  }

  // MARK: - 출발지와 도착지 교환

  /// 반대쪽 지점은 그대로 두고 선택한 장소만 교체한다.
  ///
  /// - Parameters:
  ///   - endpoint: 선택한 장소와 표시 주소다.
  ///   - field: 출발지 또는 도착지를 구분하는 값이다.
  func applyEndpoint(
    _ endpoint: WalkingEndpoint,
    to field: WalkingDirectionsViewModel.Field
  ) {
    guard var pair = self.viewModel.displayedEndpoints else { return }

    if field == .origin {
      pair.origin = endpoint
    } else {
      pair.destination = endpoint
    }
    self.updateRoute(pair)
  }

  /// 도보 경로에만 실시간 안내를 연결한다.
  private var canStartGuidance: Bool {
    self.viewModel.preview.mode == .walking && self.onStartGuidance != nil
  }

  /// 선택 표시를 버튼 안에 직접 그려 목록 전환 시 버튼과 함께 숨긴다.
  private func renderTransportButtons() {
    for case let button as UIButton in self.transportControl.arrangedSubviews {
      button.isSelected = button.tag == self.viewModel.preview.mode.rawValue
      button.backgroundColor = button.isSelected ? DirectionsPalette.buttonGreen : .clear
      button.layer.cornerRadius = 16
    }
  }

  /// 누른 탭의 이동 수단을 선택한다.
  ///
  /// - Parameter sender: 이동 수단의 순번을 태그로 가진 버튼이다.
  @IBAction private func changeTransportMode(_ sender: UIButton) {
    guard let mode = RouteTransportMode(rawValue: sender.tag) else { return }

    self.selectTransportMode(mode)
  }

  /// 두 지점을 유지한 채 새 이동 수단으로 경로를 다시 조회한다.
  ///
  /// - Parameter mode: 탭이나 오류 안내에서 선택한 이동 수단이다.
  private func selectTransportMode(_ mode: RouteTransportMode) {
    guard mode != self.viewModel.preview.mode else { return }

    self.cancelRequest()
    self.viewModel.preview.select(mode)
    self.renderTransportButtons()
    self.startButton.isHidden = mode != .walking
    self.startButton.isEnabled = self.canStartGuidance
    self.content.route = nil
    self.map.apply(self.content)
    guard
      self.originLabel.text?.isEmpty == false,
      self.destinationLabel.text?.isEmpty == false
    else {
      return
    }

    self.loadRoute(showDetails: false, origin: self.viewModel.displayedEndpoints?.entry.origin)
  }

  /// 출발지와 도착지의 이름, 주소, 좌표를 함께 바꾸고 역방향 경로를 요청한다.
  @IBAction private func swapEndpoints() {
    guard
      self.presentedViewController == nil,
      var pair = self.viewModel.displayedEndpoints
    else {
      return
    }

    pair.swap()
    self.updateRoute(pair)
  }

  /// 이전 경로의 응답과 주소 조회를 취소하고 선택한 두 지점으로 다시 조회한다.
  ///
  /// - Parameter pair: 변경을 확정할 두 지점이다.
  private func updateRoute(_ pair: WalkingEndpoints) {
    guard
      pair.origin.place.coordinate != pair.destination.place.coordinate
    else {
      self.showMessage("출발지와 도착지가 같아요. 다른 위치를 선택해 주세요.")
      return
    }

    self.cancelRequest()
    self.addressTask?.cancel()
    self.destinationAddressTask?.cancel()
    self.viewModel.replaceEndpoints(pair)
    self.originLabel.text = pair.origin.title
    self.destinationLabel.text = pair.destination.title
    self.content.route = nil
    self.content.markers = []
    self.map.apply(self.content)
    self.loadRoute(showDetails: false)

    self.addressTask = self.resolveAddress(for: .origin, in: self.originLabel)
    self.destinationAddressTask = self.resolveAddress(for: .destination, in: self.destinationLabel)
  }

  /// 교환 전 조회가 끝나도 새 지점의 주소를 덮어쓰지 않는다.
  ///
  /// - Parameters:
  ///   - field: 주소를 조회할 지점이다.
  ///   - input: 주소가 표시될 레이블이다.
  /// - Returns: 재선택이나 화면 이탈 시 취소할 작업이다.
  private func resolveAddress(
    for field: WalkingDirectionsViewModel.Field,
    in input: UILabel
  ) -> Task<Void, Never> {
    return Task { [weak self, weak input] in
      guard
        !Task.isCancelled,
        let model = self?.viewModel,
        let address = await model.resolveAddress(for: field),
        !Task.isCancelled
      else {
        return
      }

      input?.text = address
    }
  }

  // MARK: - 지도 조작

  /// 현재 중심에서 지도를 한 단계 확대합니다.
  @IBAction private func zoomIn() {
    self.camera.zoomLevel += 1
    self.moveCamera()
  }

  /// 현재 중심에서 지도를 한 단계 축소합니다.
  @IBAction private func zoomOut() {
    self.camera.zoomLevel -= 1
    self.moveCamera()
  }

  /// 지도 중심과 확대 단계를 적용합니다.
  private func moveCamera() {
    self.view.endEditing(true)
    self.map.moveCamera(to: self.camera, animated: true)
    self.renderZoomButtons()
  }

  /// 확대 단계가 범위를 벗어나지 않도록 버튼을 갱신합니다.
  private func renderZoomButtons() {
    /// 지도 준비 전에는 두 버튼을 비활성화한다.
    let range = self.map.zoomRange
    self.zoomOutButton.isEnabled = range.contains(self.camera.zoomLevel)
      && self.camera.zoomLevel > range.lowerBound
    self.zoomInButton.isEnabled = range.contains(self.camera.zoomLevel)
      && self.camera.zoomLevel < range.upperBound
  }

  /// 출발지 주소를 채우되 이미 확인한 최신 위치는 덮어쓰지 않는다.
  ///
  /// - Parameter origin: 상세에서 확인한 출발 좌표이며 없으면 현재 위치를 요청한다.
  private func fillCurrentAddress(origin: Coordinate? = nil) {
    self.addressTask?.cancel()
    self.addressTask = Task { [weak self] in
      /// 위치 및 주소를 조회하는 화면 상태다.
      guard let model = self?.viewModel else { return }

      /// 첫 진입 시 권한을 확인해 얻은 기기 위치다.
      let point: Coordinate
      if let origin {
        point = origin
      } else {
        guard let current = try? await model.locationService.currentCoordinate() else { return }

        point = current
      }
      guard !Task.isCancelled else { return }

      if let self, self.content.currentLocation == nil {
        self.content.currentLocation = point
        self.map.apply(self.content)
      }

      /// 기기 좌표로 확인한 동 단위 주소다.
      guard
        let address = await model.loadLocationAddress(at: point),
        !Task.isCancelled
      else {
        return
      }

      self?.originLabel.text = address
    }
  }

  /// 출발지와 경로, 확대 단계와 방향을 유지하며 현재 위치로 한 번 이동한다.
  @IBAction private func locate() {
    self.performRequest(indicator: self.locateButton) {
      /// 버튼을 누른 시점에 다시 확인한 기기 위치다.
      let coordinate = try await self.viewModel.locationService.currentCoordinate()

      try Task.checkCancellation()

      self.camera.center = coordinate
      self.content.currentLocation = coordinate
      self.map.apply(self.content)
      self.moveCamera()
    }
  }

  /// 조회 중에는 안내 시작을 한 번만 예약하고, 경로가 준비되면 출발지를 재확인한다.
  @IBAction private func startDirections() {
    self.view.endEditing(true)
    guard self.canStartGuidance, let onStartGuidance = self.onStartGuidance else { return }

    if self.viewModel.preview.route == nil, self.request != nil {
      self.startAfterPreview = true
      self.startButton.isEnabled = false
      self.startButton.configuration?.showsActivityIndicator = true
      return
    }
    /// 상세에서 넘겨받은 주소는 경로 조회가 끝나기 전에도 사용할 수 있다.
    let address = self.destinationLabel.text?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    self.performRequest(indicator: self.startButton) {
      do {
        /// 출발지는 기기 위치를 사용하고 목적지는 조회한 목적지 좌표를 우선한다.
        let (origin, destination) = try await self.viewModel.guidanceEndpoints(
          cachedDestination: self.viewModel.preview.entry?.destination,
          address: address
        )

        try Task.checkCancellation()

        /// 위치 오차가 작으면 미리보기의 출발점과 경로를 함께 유지한다.
        let route = self.viewModel.preview.reusableRoute(from: origin, to: destination)
        if let activities = self.activities, let active = activities.model.store.activeExecution(),
          active.placeID == destination.id, active.destination == destination.coordinate {
          /// 출발지가 바뀐 경우에는 기존 경로로 일정을 계산하지 않는다.
          let verified: WalkingRoute
          if let route {
            verified = route
          } else {
            verified = try await self.viewModel.activityRoute(
              from: origin,
              to: destination.coordinate
            )
          }

          try Task.checkCancellation()

          activities.confirm(active, origin: origin, route: verified, from: self) {
            onStartGuidance(origin, destination, verified)
          }
          return
        }
        if let pair = self.viewModel.selectedEndpoints, !pair.origin.isCurrentLocation {
          guard
            GeoMath.distanceMeters(from: origin, to: destination.coordinate) > 1
          else {
            self.showMessage("현재 위치가 도착지와 같아요.")
            return
          }

          if GeoMath.distanceMeters(from: origin, to: pair.origin.place.coordinate) > 50 {
            self.confirmCurrentOrigin {
              onStartGuidance(origin, destination, route)
            }
            return
          }
        }
        onStartGuidance(origin, destination, route)
      } catch WalkingDirectionsViewModel.InputError.choose(let field, let candidates) {
        try Task.checkCancellation()

        self.choose(field: field, candidates: candidates, showDetails: false, start: true)
      }
    }
  }

  /// 직접 선택한 출발지가 멀면 실제 위치로 안내를 시작할지 확인한다.
  ///
  /// - Parameter start: 사용자가 동의한 경우에 실행할 안내 전환이다.
  private func confirmCurrentOrigin(_ start: @escaping () -> Void) {
    /// 경로 미리보기의 출발지와 실제 위치가 다른 이유를 안내한다.
    let alert = UIAlertController(
      title: "출발지가 현재 위치와 달라요.",
      message: "현재 위치에서 목적지까지 경로를 다시 찾을까요?",
      preferredStyle: .alert
    )

    alert.addAction(UIAlertAction(title: "취소", style: .cancel))
    alert.addAction(UIAlertAction(title: "현재 위치로 출발", style: .default) { _ in start() })
    self.present(alert, animated: true)
  }

  /// 지도에 표시된 경로를 재사용하고 조회 실패 후에는 경로를 다시 요청한다.
  @IBAction private func showRouteDetails() {
    guard self.presentedViewController == nil else { return }

    if self.viewModel.preview.mode == .transit, self.viewModel.preview.route == nil {
      self.openTransitList()
      return
    }
    guard
      let cached = self.viewModel.preview.entry,
      let route = self.viewModel.preview.route
    else {
      self.loadRoute(showDetails: true)
      return
    }

    /// 현재 표시 중인 출발지와 실제 경로 응답으로 만든 상세 정보다.
    let details = WalkingRouteDetails(
      origin: self.originLabel.text ?? WalkingDirectionsViewModel.currentLocation,
      destination: cached.destination.name,
      route: route,
      mode: self.viewModel.preview.mode
    )

    MainMapCoordinator.presentRouteDetails(
      details,
      from: self,
      onStart: self.canStartGuidance ? { [weak self] in self?.startDirections() } : nil
    )
  }

  /// 위치를 확인하면 두 핀을 먼저 표시하고 경로를 받아 선을 연결합니다.
  ///
  /// - Parameters:
  ///   - showDetails: 조회 성공 후 경로 상세 시트를 열지 나타낸다.
  ///   - initialOrigin: 첫 조회에서 사용할 상세 화면의 출발 좌표다.
  private func loadRoute(showDetails: Bool, origin initialOrigin: Coordinate? = nil) {
    /// 공백을 제외한 출발지입니다.
    let from = self.originLabel.text?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    /// 공백을 제외한 목적지입니다.
    let to = self.destinationLabel.text?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    self.transitPicker.isHidden = true
    /// 경로 후보가 확인될 때까지 주소와 이동 수단 탭을 그대로 둔다.
    let isTransit = self.viewModel.preview.mode == .transit
    self.showSurface(.loading)
    self.detailsButton.configuration?.title = isTransit ? "경로 선택" : "경로 상세"
    self.detailsButton.configuration?.subtitle = nil
    self.performRequest(indicator: self.detailsButton, showDetails: showDetails) {
      do {
        /// 재시도에서는 기기 위치와 목적지 주소를 다시 조회하지 않는다.
        let entry = try await self.viewModel.preview.resolveEntry {
          /// 첫 조회에서 확정한 출발 좌표와 도착 장소다.
          let points = try await self.viewModel.endpoints(
            from: from,
            to: to,
            current: initialOrigin
          )

          return WalkingRouteEntry(origin: points.origin, destination: points.destination)
        }

        try Task.checkCancellation()

        self.content.markers = []
        if self.viewModel.usesCurrentLocation(from) {
          self.content.currentLocation = entry.origin
        }
        self.content.route = MapRoutePath(
          origin: entry.origin,
          destination: entry.destination.coordinate,
          points: nil,
          mode: self.viewModel.preview.mode
        )
        self.map.apply(self.content)
        if self.viewModel.selectedEndpoints != nil {
          self.showOverview()
        }

        /// 실패해도 최초 요청 좌표를 유지하는 경로다.
        let route: WalkingRoute

        do {
          route = try await self.viewModel.preview.load(using: self.viewModel.routeService)
        } catch {
          try Task.checkCancellation()

          if self.viewModel.preview.mode == .transit, error as? ServiceError == .noRoute {
            self.showSurface(.empty)
            return
          }
          self.showSurface(.map)
          self.showOverview()
          self.showRouteFailure(error, showDetails: showDetails)
          return
        }

        try Task.checkCancellation()

        if self.viewModel.preview.mode == .transit {
          self.showOverview()
          self.openTransitList()
          return
        }
        self.renderPreview(route)
        if self.surface == .loading {
          self.showSurface(.map)
        }
        if self.startAfterPreview {
          self.startDirections()
        } else if showDetails {
          self.showRouteDetails()
        }
      } catch WalkingDirectionsViewModel.InputError.choose(let field, let candidates) {
        try Task.checkCancellation()

        self.showSurface(.map)
        self.choose(field: field, candidates: candidates, showDetails: showDetails)
      }
    }
  }

  /// 길찾기에서 한 번에 하나만 표시하는 화면이다.
  private enum Surface {
    /// 경로 미리보기 지도다.
    case map
    /// 주소와 탭을 유지한 채 선택한 이동 수단의 경로를 준비한다.
    case loading
    /// 대중교통 후보를 선택하는 전체 화면이다.
    case list
    /// 대중교통 경로가 없을 때 도보 전환을 안내하는 화면이다.
    case empty
  }

  /// 경로 조회 중에는 이전 지도를 가리고 결과에 맞춰 지도, 대중교통 목록 또는 빈 화면을 표시한다.
  ///
  /// - Parameter surface: 조회 또는 선택 결과에 따라 보여 줄 화면이다.
  private func showSurface(_ surface: Surface) {
    self.surface = surface
    /// 대중교통은 목록이 먼저 열리므로 조회 중 하단 경로 패널을 숨긴다.
    let mode = self.viewModel.preview.mode
    /// 지도 미리보기는 실제 크기로 배치한 상태에서 경로 전체를 맞춘다.
    let usesMap = surface == .map || (surface == .loading && mode != .transit)
    /// 지도와 경로가 모두 준비됐을 때만 핀과 경로선을 함께 보여 준다.
    let showsMap = surface == .map && !self.isMapLoading
    if surface == .loading || (surface == .map && self.isMapLoading) {
      self.loadingSpinner.accessibilityLabel = surface == .loading
        ? "\(mode.title) 경로를 찾고 있어요." : "지도를 준비하고 있어요."
      self.loadingSpinner.startAnimating()
    } else {
      self.loadingSpinner.stopAnimating()
    }
    self.directionsTitle.isHidden = surface == .list
    self.previewBackButton.isHidden = surface == .list
    self.addressCard.isHidden = surface == .list
    self.transportControl.isHidden = surface == .list
    self.transitList.isHidden = surface != .list
    self.transitEmptyView.isHidden = surface != .empty
    self.mapView.isHidden = !usesMap
    self.mapView.alpha = showsMap ? 1 : 0
    self.mapControls.isHidden = !showsMap
    self.routePanel.isHidden = !usesMap
    if surface == .empty {
      UIAccessibility.post(notification: .screenChanged, argument: self.transitEmptyView)
    }
  }

  /// 자전거와 자동차 요약은 도보 버튼 높이를 유지하도록 제목과 한 줄에 표시한다.
  ///
  /// - Parameter route: 미리보기에 선택된 경로다.
  private func renderPreview(_ route: WalkingRoute) {
    /// 현재 화면에 유효한 경로 후보와 이동 수단이다.
    let preview = self.viewModel.preview
    if preview.mode != .walking {
      /// 이동 수단과 예상 시간, 거리를 묶은 한 줄 요약이다.
      let summary = WalkingRouteDetails.summary(for: route, mode: preview.mode)
      if preview.mode == .transit {
        self.detailsButton.configuration?.subtitle = summary
      } else {
        self.detailsButton.configuration?.title = "경로 상세  ·  " + summary
      }
    }
    if let transit = route.transit {
      self.transitPicker.isHidden = false
      self.transitPicker.configuration?.title = "경로 목록 · " + transit.lines
      self.transitPicker.configuration?.subtitle = transit.costSummary
      self.detailsButton.configuration?.title = "경로 상세"
    }
    self.content.route?.points = route.coordinates
    self.map.apply(self.content)
    self.showOverview()
  }

  /// 기존 후보가 있으면 추가 호출 없이 전체 화면 목록을 다시 연다.
  @IBAction private func openTransitList() {
    /// 현재 지점에 대응하는 후보와 선택 상태다.
    let preview = self.viewModel.preview
    guard preview.mode == .transit else { return }
    guard
      !preview.options.isEmpty
    else {
      self.loadRoute(showDetails: false)
      return
    }

    self.transitList.show(
      preview.options,
      selectedIndex: preview.selectedIndex,
      from: self.originLabel.text ?? "",
      to: self.destinationLabel.text ?? ""
    )
    self.showSurface(.list)
  }

  /// 후보 목록을 닫고 이미 선택한 경로가 있으면 그대로 유지한다.
  @IBAction private func closeTransitList() {
    self.cancelRequest()
    self.showSurface(.map)

    /// 목록에서 돌아왔을 때 화면 읽기 초점을 선택된 이동 수단으로 복원한다.
    let selected = self.transportControl.arrangedSubviews.first { view in
      view.tag == RouteTransportMode.transit.rawValue
    }

    UIAccessibility.post(notification: .screenChanged, argument: selected)
  }

  /// 탭의 행에 해당하는 원본 경로만 지도에 표시한다.
  ///
  /// - Parameter index: 서버가 제공한 전체 후보에서의 순번이다.
  private func selectTransitRoute(at index: Int) {
    /// 이동 수단이 바뀌기 전의 후보를 적용하지 않도록 확인한다.
    let preview = self.viewModel.preview
    guard preview.mode == .transit, preview.options.indices.contains(index) else { return }

    preview.chooseRoute(at: index)
    self.showSurface(.map)
    self.renderPreview(preview.options[index])
    UIAccessibility.post(notification: .screenChanged, argument: self.transitPicker)
  }

  /// 경로 조회만 실패했을 때 동일한 좌표로 다시 조회하거나 상세로 복귀한다.
  ///
  /// - Parameters:
  ///   - error: 경로 서비스에서 전달한 실패 원인이다.
  ///   - showDetails: 성공하면 경로 상세 시트를 열지 나타낸다.
  private func showRouteFailure(_ error: Error, showDetails: Bool) {
    /// 좌표 확인 실패와 구분해서 표시할 경로 조회 오류다.
    let message: String
    switch error as? ServiceError {
    case .noRoute:
      message = "\(self.viewModel.preview.mode.title) 경로를 찾지 못했어요."
    case .routeTooFar:
      message = "거리가 너무 멀어 \(self.viewModel.preview.mode.title) 경로를 만들 수 없어요."
    default:
      message = (error as? ServiceError)?.userMessage ?? "경로를 불러오지 못했어요."
    }
    /// 재시도 여부를 선택할 안내창이다.
    let alert = UIAlertController(title: message, message: nil, preferredStyle: .alert)
    alert.addAction(UIAlertAction(title: "다시 시도", style: .default) { [weak self] _ in
      self?.loadRoute(showDetails: showDetails)
    })
    if self.viewModel.preview.mode != .walking {
      alert.addAction(UIAlertAction(title: "도보로 보기", style: .default) { [weak self] _ in
        self?.selectTransportMode(.walking)
      })
    }
    alert.addAction(UIAlertAction(title: "안내 종료", style: .cancel) { [weak self] _ in
      self?.goBack()
    })
    self.presentWhenVisible(alert)
  }

  /// 진입 애니메이션 중 오류 창이 화면 전환과 겹치지 않도록 한다.
  ///
  /// - Parameter alert: 지도나 경로 조회에 실패했을 때 보여 줄 안내 창이다.
  private func presentWhenVisible(_ alert: UIAlertController) {
    if self.isMovingToParent || self.isBeingPresented {
      self.initialAlert = alert
    } else if self.view.window != nil, self.presentedViewController == nil {
      self.present(alert, animated: true)
    }
  }

  /// 주소 카드와 지도 버튼을 피해 양쪽 핀과 경로의 굴곡까지 한 화면에 담습니다.
  private func showOverview() {
    /// 조회 중에도 두 끝점의 좌표를 제공하는 경로입니다.
    guard let route = self.content.route else { return }

    self.view.layoutIfNeeded()
    /// 지도 좌표계에서 확대 버튼이 차지하는 영역이다.
    let buttonFrame = self.zoomInButton.convert(self.zoomInButton.bounds, to: self.mapView)
    /// 헤더 아래에서 시작하는 지도 좌표계로 하단 패널의 위치를 변환한다.
    let panel = self.routePanel.convert(self.routePanel.bounds, to: self.mapView)

    /// 출발지와 도착지를 포함해 북쪽을 위로 둔 경로 범위를 구한다.
    let viewport = WalkingViewport(
      origin: route.origin,
      destination: route.destination,
      points: route.points ?? [],
      size: self.mapView.bounds.size,
      top: 64,
      bottom: self.mapView.bounds.maxY - panel.minY + 24,
      side: WalkingViewport.pinMargin,
      controlsWidth: max(0, self.mapView.bounds.maxX - buttonFrame.minX),
      mode: route.mode
    )

    self.map.fit(viewport)
  }

  /// 같은 이름의 여러 장소 중 실제로 사용할 위치를 선택합니다.
  ///
  /// - Parameters:
  ///   - field: 후보를 반영할 출발지 또는 도착지입니다.
  ///   - candidates: 검색된 장소 목록입니다.
  ///   - showDetails: 선택 후 경로 상세 시트를 열지 나타낸다.
  ///   - start: 선택 직후 안내를 시작할지 나타낸다.
  private func choose(
    field: WalkingDirectionsViewModel.Field,
    candidates: [Place],
    showDetails: Bool,
    start: Bool = false
  ) {
    /// 후보와 주소를 표시할 선택 창입니다.
    let alert = UIAlertController(
      title: "\(field.rawValue) 선택",
      message: nil,
      preferredStyle: .alert
    )

    /// 위치 선택 창에 표시할 개별 검색 결과입니다.
    for place in candidates {
      /// 같은 이름의 장소를 구분할 주소를 포함한 제목입니다.
      let title = [place.name, place.details?.address].compactMap { $0 }.joined(separator: " · ")
      alert.addAction(
        UIAlertAction(title: title, style: .default) { [weak self] _ in
          guard let self else { return }

          self.viewModel.select(place, for: field)
          /// 사용자가 선택한 위치를 표시할 레이블입니다.
          let input = field == .origin ? self.originLabel : self.destinationLabel
          input?.text = place.name
          if start {
            self.startDirections()
          } else {
            self.loadRoute(showDetails: showDetails)
          }
        }
      )
    }
    alert.addAction(UIAlertAction(title: "취소", style: .cancel))
    self.present(alert, animated: true)
  }

  /// 이전 요청을 중단하고 버튼을 다시 사용할 수 있게 합니다.
  private func cancelRequest() {
    self.request?.cancel()
    self.finishRequest()
  }

  /// 조회 종료 또는 취소 시 보류한 안내 시작과 진행 표시를 지우고 버튼을 복구한다.
  private func finishRequest() {
    self.request = nil
    self.startAfterPreview = false
    self.locateButton.configuration?.showsActivityIndicator = false
    self.locateButton.isEnabled = true
    self.startButton.configuration?.showsActivityIndicator = false
    self.startButton.isEnabled = self.canStartGuidance
    self.detailsButton.configuration?.showsActivityIndicator = false
    if self.viewModel.preview.mode != .transit,
      self.viewModel.preview.mode == .walking || self.viewModel.preview.route == nil {
      self.detailsButton.configuration?.title = "경로 상세"
    }
    self.detailsButton.isEnabled = true
  }

  /// 입력이 바뀌거나 화면을 닫으면 이전 요청의 결과를 무시합니다.
  ///
  /// - Parameters:
  ///   - indicator: 진행 상태를 표시할 버튼입니다.
  ///   - showDetails: 위치 재시도 후 경로 상세를 열지 나타낸다.
  ///   - work: 현재 위치 확인이나 경로 조회를 수행하는 작업입니다.
  private func performRequest(
    indicator: UIButton? = nil,
    showDetails: Bool = false,
    _ work: @escaping () async throws -> Void
  ) {
    self.view.endEditing(true)
    self.cancelRequest()
    self.locateButton.isEnabled = false
    if indicator === self.detailsButton, self.viewModel.preview.mode != .transit {
      self.detailsButton.configuration?.title = "경로 찾는 중"
    }
    indicator?.configuration?.showsActivityIndicator = true
    self.startButton.isEnabled = self.canStartGuidance && indicator === self.detailsButton
    self.detailsButton.isEnabled = false
    self.request = Task {
      defer {
        if !Task.isCancelled {
          self.finishRequest()
        }
      }

      do {
        try await work()
      } catch {
        guard !Task.isCancelled else { return }

        self.showSurface(.map)
        switch error {
        case WalkingDirectionsViewModel.InputError.notFound(let field):
          self.showMessage("\(field.rawValue) 주소나 장소명을 확인해 주세요.")
        case let location as LocationError:
          self.showLocationProblem(location, indicator: indicator, showDetails: showDetails)
        case let service as ServiceError:
          self.showMessage(service.userMessage)
        default:
          self.showMessage("위치를 확인하지 못했어요. 다시 시도해 주세요.")
        }
      }
    }
  }

  /// 위치 접근을 다시 허용하거나 같은 동작을 재시도할 수 있도록 안내한다.
  ///
  /// - Parameters:
  ///   - error: 현재 위치를 받지 못한 이유다.
  ///   - indicator: 다시 실행할 위치 요청을 구분하는 버튼이다.
  ///   - showDetails: 위치 재시도 후 경로 상세를 열지 나타낸다.
  private func showLocationProblem(
    _ error: LocationError,
    indicator: UIButton?,
    showDetails: Bool
  ) {
    MainMapCoordinator.showWalkingLocationProblem(error, from: self) {
      [weak self, weak indicator] in
      guard let self else { return }

      if indicator === self.locateButton {
        self.locate()
      } else if indicator === self.startButton {
        self.startDirections()
      } else {
        self.fillCurrentAddress()
        self.loadRoute(showDetails: showDetails)
      }
    }
  }

  /// 기능 안내나 지도 조회 오류를 확인 창으로 표시합니다.
  ///
  /// - Parameter message: 사용자에게 표시할 안내입니다.
  private func showMessage(_ message: String) {
    /// 확인 버튼으로 닫는 안내 창입니다.
    let alert = UIAlertController(title: message, message: nil, preferredStyle: .alert)
    alert.addAction(UIAlertAction(title: "확인", style: .default))
    self.presentWhenVisible(alert)
  }
}

/// 지도 이동과 탭을 길안내 화면에 반영합니다.
extension WalkingDirectionsViewController: MapDisplayingDelegate {
  /// 길찾기 화면에서는 사용자가 지도를 자유롭게 움직일 수 있다.
  ///
  /// - Parameter map: 사용자가 조작한 지도다.
  func mapDisplayWillMoveByUser(_ map: MapDisplaying) {}

  /// 지도 준비가 끝나도 선택한 경로가 도착하기 전에는 진행 화면을 유지한다.
  ///
  /// - Parameter map: 준비된 지도다.
  func mapDisplayDidBecomeReady(_ map: MapDisplaying) {
    guard self.map === map else { return }

    MapRetryPrompt.dismiss(in: self.mapView)
    self.isMapLoading = false
    self.renderZoomButtons()
    if self.surface == .map {
      self.showSurface(.map)
    }
  }

  /// 위치 표시를 누르면 키보드를 닫습니다.
  ///
  /// - Parameters:
  ///   - map: 탭을 감지한 지도입니다.
  ///   - id: 선택한 장소의 식별자입니다.
  func mapDisplay(_ map: MapDisplaying, didTapMarkerWith id: String) {
    self.view.endEditing(true)
  }

  /// 지도 빈 곳을 누르면 키보드를 닫습니다.
  ///
  /// - Parameter map: 탭을 감지한 지도입니다.
  func mapDisplayDidTapBlankArea(_ map: MapDisplaying) {
    self.view.endEditing(true)
  }

  /// 손으로 이동하거나 확대한 지도 위치를 버튼 조작에도 적용합니다.
  ///
  /// - Parameters:
  ///   - map: 이동한 지도입니다.
  ///   - camera: 이동 후 중심과 확대 단계입니다.
  func mapDisplay(_ map: MapDisplaying, didStopMovingCameraTo camera: MapCamera) {
    self.camera = camera
    self.renderZoomButtons()
  }

  /// 지도 사용에 실패한 이유를 표시합니다.
  ///
  /// - Parameters:
  ///   - map: 실패를 알린 지도입니다.
  ///   - message: 사용자에게 표시할 오류입니다.
  func mapDisplay(_ map: MapDisplaying, didFailWith message: String) {
    guard self.map === map else { return }

    self.isMapLoading = false
    if self.surface == .map {
      self.showSurface(.map)
    }
    MapRetryPrompt.show(message, in: self.mapView) { [weak self, weak map] in
      guard let self, let map, self.map === map, map.delegate === self else { return }

      self.isMapLoading = true
      if self.surface == .map {
        self.showSurface(.map)
      }
      map.attach(to: self.mapView)
    }
  }
}

/// 길찾기 화면에서 사용하는 색상 모음입니다.
enum DirectionsPalette {
  /// 안내 시작 버튼과 경로에 사용하는 녹색입니다.
  static let buttonGreen = UIColor(red: 0.29, green: 0.45, blue: 0.14, alpha: 1)
  /// 화면 모드에 맞춰 조정하는 경로 상세 글자와 테두리 색상입니다.
  static let textGreen = UIColor { traits in
    traits.userInterfaceStyle == .dark
      ? UIColor(red: 0.73, green: 0.84, blue: 0.59, alpha: 1)
      : DirectionsPalette.buttonGreen
  }

  /// 주소 카드와 지도 조작 버튼의 배경색입니다.
  static let surface = UIColor { traits in
    traits.userInterfaceStyle == .dark
      ? UIColor(red: 0.19, green: 0.21, blue: 0.17, alpha: 1)
      : UIColor(red: 1, green: 0.99, blue: 0.96, alpha: 1)
  }
  /// 화면과 하단 경로 패널의 배경색입니다.
  static let paper = UIColor { traits in
    traits.userInterfaceStyle == .dark
      ? UIColor(red: 0.13, green: 0.15, blue: 0.12, alpha: 1)
      : UIColor(red: 0.98, green: 0.96, blue: 0.91, alpha: 1)
  }
}
