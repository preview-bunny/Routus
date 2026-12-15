import UIKit

/// 카카오맵에서 출발지와 도착지를 편집하고 도보 경로를 확인합니다.
final class WalkingDirectionsViewController: UIViewController {
  /// 출발지와 도착지 주소를 담는 카드입니다.
  @IBOutlet private weak var addressCard: UIView!
  /// 현재 위치나 직접 입력한 출발지를 표시합니다.
  @IBOutlet private weak var originField: UITextField!
  /// 상세 화면에서 선택하거나 직접 입력한 도착지를 표시합니다.
  @IBOutlet private weak var destinationField: UITextField!

  /// 미리보기 중 출발 위치와 경로 요약을 보여주는 카드입니다.
  @IBOutlet private weak var previewCard: UIView!
  /// 경로 조회에 사용한 출발지 이름입니다.
  @IBOutlet private weak var previewOrigin: UILabel!
  /// 미리보기 경로의 도보 시간과 거리입니다.
  @IBOutlet private weak var previewSummary: UILabel!

  /// 카카오맵을 배경에 표시하는 영역입니다.
  @IBOutlet private weak var mapView: UIView!
  /// 미리보기와 안내 시작 버튼을 담는 하단 영역입니다.
  @IBOutlet private weak var routePanel: UIView!

  /// 내비게이션 바가 없을 때 표시하는 닫기 영역입니다.
  @IBOutlet private weak var standaloneBackControl: UIView!
  /// 닫기 영역을 숨길 때 여백도 제거하는 높이 제약입니다.
  @IBOutlet private weak var standaloneBackHeight: NSLayoutConstraint!

  /// 내 위치 보기와 이전 경로 화면을 전환한다.
  @IBOutlet private weak var locateButton: UIButton!
  /// 지도를 한 단계 확대하는 버튼입니다.
  @IBOutlet private weak var zoomInButton: UIButton!
  /// 지도를 한 단계 축소하는 버튼입니다.
  @IBOutlet private weak var zoomOutButton: UIButton!

  /// 경로 미리보기를 요청하는 버튼입니다.
  @IBOutlet private weak var previewButton: UIButton!
  /// 도보 안내 시작을 요청하는 버튼입니다.
  @IBOutlet private weak var startButton: UIButton!

  /// 현재 출발지와 목적지, 재사용할 수 있는 경로를 지도에 전달한다.
  var onStartGuidance: ((Coordinate, Place, WalkingRoute?) -> Void)?
  /// 미리보기 조회에 성공한 출발지와 목적지, 경로를 보관한다.
  private var preview: (origin: Coordinate, destination: Place, route: WalkingRoute)?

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
  /// 입력 변경이나 화면 이탈 시 취소할 요청입니다.
  private var request: Task<Void, Never>?
  /// 출발지 입력과 독립적으로 진행하는 현재 위치 주소 조회입니다.
  private var addressTask: Task<Void, Never>?

  /// 단독으로 연 화면에서 사용할 초기 도착 주소입니다.
  var destinationAddress: String?

  /// 메인 지도와 동일한 서비스로 입력 화면을 구성합니다.
  ///
  /// - Parameters:
  ///   - dependencies: 지도와 검색, 위치 및 경로 서비스입니다.
  ///   - destination: 상세에서 선택한 장소입니다.
  func configure(dependencies: AppDependencies, destination: Place?) {
    self.viewModel = WalkingDirectionsViewModel(
      dependencies: dependencies,
      destination: destination
    )
    self.map = dependencies.makeMapDisplay()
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
    self.startButton.isEnabled = self.onStartGuidance != nil
    self.originField.text = WalkingDirectionsViewModel.currentLocation
    self.originField.accessibilityLabel = "출발지"
    self.destinationField.text = self.viewModel.destination == nil
      ? self.destinationAddress : self.viewModel.destinationText
    self.destinationField.accessibilityLabel = "도착지"
    self.map.delegate = self
    /// 상세에서 전달받아 지도에 표시할 목적지입니다.
    if let place = self.viewModel.destination {
      self.camera.center = place.coordinate
      self.content.markers = [
        MapMarker(id: place.id, coordinate: place.coordinate, isSelected: true)
      ]
    }
    self.renderZoomButtons()
  }

  /// 화면 전환 방식에 맞춰 뒤로 가기 버튼과 지도 렌더링을 설정합니다.
  ///
  /// - Parameter animated: 화면 전환에 애니메이션을 적용할지 나타냅니다.
  override func viewWillAppear(_ animated: Bool) {
    super.viewWillAppear(animated)
    /// 내비게이션 바 대신 별도 닫기 버튼이 필요한지 나타냅니다.
    let isStandalone = self.navigationController == nil
    self.standaloneBackControl.isHidden = !isStandalone
    self.standaloneBackHeight.constant = isStandalone ? 44 : 0
    self.navigationController?.setNavigationBarHidden(false, animated: animated)
    if !self.needsInitialRoute { self.resumeMap() }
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

  /// 화면 전환이 끝나면 지도 엔진을 준비하고 도보 경로를 조회한다.
  ///
  /// - Parameter animated: 전환에 애니메이션을 적용했는지 나타냅니다.
  override func viewDidAppear(_ animated: Bool) {
    super.viewDidAppear(animated)
    guard self.needsInitialRoute else { return }
    self.needsInitialRoute = false
    self.map.attach(to: self.mapView)
    self.map.moveCamera(to: self.camera, animated: false)
    self.map.apply(self.content)
    self.resumeMap()
    self.fillCurrentAddress()
    guard self.destinationField.hasText, !self.originField.isEditing,
      !self.destinationField.isEditing else { return }

    self.loadRoute(zoomToOrigin: false)
  }

  /// 화면을 떠날 때 조회와 지도 그리기를 중단합니다.
  ///
  /// - Parameter animated: 화면 전환에 애니메이션을 적용할지 나타냅니다.
  override func viewWillDisappear(_ animated: Bool) {
    super.viewWillDisappear(animated)
    self.addressTask?.cancel()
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
    self.map.setActive(false)
  }

  /// 앱이 활성화되면 지도를 다시 그립니다.
  @objc private func resumeMap() {
    self.map.setActive(true)
  }

  // MARK: - 화면 구성

  /// 주소 카드와 경로 패널, 지도 조작 버튼의 모양을 설정합니다.
  private func styleScreen() {
    self.view.backgroundColor = DirectionsPalette.paper
    self.addressCard.backgroundColor = DirectionsPalette.surface
    self.addressCard.layer.cornerRadius = 18
    self.previewCard.layer.cornerRadius = 22
    self.routePanel.backgroundColor = DirectionsPalette.paper
    self.routePanel.layer.cornerRadius = 24
    self.routePanel.layer.maskedCorners = [.layerMinXMinYCorner, .layerMaxXMinYCorner]

    self.renderLocateButton()
    self.setIcon("plus", title: "지도 확대", on: self.zoomInButton)
    self.setIcon("minus", title: "지도 축소", on: self.zoomOutButton)

    /// 안내 시작 버튼의 제목과 채우기 색상 설정입니다.
    var start = UIButton.Configuration.filled()
    start.title = "안내 시작"
    start.baseBackgroundColor = DirectionsPalette.buttonGreen
    start.baseForegroundColor = .white
    start.cornerStyle = .large
    self.startButton.configuration = start

    /// 미리보기 버튼의 제목과 테두리 설정입니다.
    var preview = UIButton.Configuration.bordered()
    preview.title = "미리보기"
    preview.cornerStyle = .large
    preview.baseForegroundColor = DirectionsPalette.textGreen
    preview.background.strokeColor = DirectionsPalette.textGreen
    preview.background.strokeWidth = 1
    self.previewButton.configuration = preview
  }

  /// 지도 조작 버튼에 아이콘과 접근성 이름을 적용합니다.
  ///
  /// - Parameters:
  ///   - symbol: 아이콘으로 사용할 시스템 이미지 이름입니다.
  ///   - title: 화면 읽기 기능으로 안내할 버튼 이름입니다.
  ///   - button: 아이콘과 이름을 적용할 버튼입니다.
  private func setIcon(_ symbol: String, title: String, on button: UIButton) {
    /// 아이콘의 크기와 배경색을 지정할 버튼 설정입니다.
    var configuration = UIButton.Configuration.filled()
    configuration.image = UIImage(systemName: symbol)
    configuration.preferredSymbolConfigurationForImage = UIImage.SymbolConfiguration(
      pointSize: 17,
      weight: .semibold
    )
    configuration.baseBackgroundColor = DirectionsPalette.surface
    configuration.baseForegroundColor = .label
    configuration.cornerStyle = .medium
    button.configuration = configuration
    button.accessibilityLabel = title
  }

  // MARK: - 화면 입력

  /// 독립적으로 표시한 길안내 화면을 닫습니다.
  @IBAction private func goBack() {
    self.dismiss(animated: true)
  }

  /// 출발지에서 다음을 누르면 도착지로 이동하고 완료를 누르면 키보드를 닫습니다.
  ///
  /// - Parameter sender: 키보드의 다음 또는 완료 버튼을 누른 입력란입니다.
  @IBAction private func finishEditing(_ sender: UITextField) {
    if sender === self.originField {
      self.destinationField.becomeFirstResponder()
    } else {
      sender.resignFirstResponder()
    }
  }

  /// 직접 수정 시 키보드를 닫고 입력값과 경로는 그대로 유지합니다.
  private func showEditingUnavailable() {
    guard self.presentedViewController == nil else { return }
    self.view.endEditing(true)
    self.showMessage("출발지와 도착지 수정 기능은 아직 준비 중이에요.")
  }

  /// 출발지와 도착지를 유지하고 전환 기능의 준비 상태를 알린다.
  @IBAction private func swapEndpoints() {
    guard self.presentedViewController == nil else { return }
    self.view.endEditing(true)
    self.showMessage("아직 준비중입니다.")
  }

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

  /// 현재 위치의 주소를 채우되 내 위치 보기로 전환한 지도는 덮어쓰지 않는다.
  private func fillCurrentAddress() {
    self.addressTask?.cancel()
    self.addressTask = Task { [weak self] in
      /// 위치 및 주소를 조회하는 화면 상태다.
      guard let model = self?.viewModel else { return }
      /// 첫 진입 시 권한을 확인해 얻은 기기 위치다.
      guard let point = try? await model.locationService.currentCoordinate(),
        !Task.isCancelled else { return }
      if let self, model.savedRouteView == nil {
        self.content.currentLocation = point
        self.map.apply(self.content)
      }

      /// 기기 좌표로 확인한 동 단위 주소다.
      guard let address = await model.loadLocationAddress(at: point), !Task.isCancelled else {
        return
      }
      self?.originField.text = address
    }
  }

  /// 경로와 출발지를 변경하지 않고 내 위치를 보는 화면을 켜거나 끈다.
  @IBAction private func locate() {
    if self.viewModel.savedRouteView != nil {
      self.restoreRouteView()
      return
    }

    self.performRequest(indicator: self.locateButton) {
      /// 지도를 이동할 현재 위치를 확인한다.
      let coordinate = try await self.viewModel.locationService.currentCoordinate()
      try Task.checkCancellation()
      self.camera = self.viewModel.focusOnLocation(
        coordinate,
        camera: self.camera,
        showsPreview: !self.previewCard.isHidden
      )
      self.previewCard.isHidden = true
      self.addressCard.isHidden = false
      self.content.currentLocation = coordinate
      self.map.apply(self.content)
      self.renderLocateButton()
      self.moveCamera()
    }
  }

  /// 내 위치 보기 전에 표시하던 경로와 지도 범위, 미리보기 카드를 복원한다.
  private func restoreRouteView() {
    guard let saved = self.viewModel.restoreRouteView() else { return }
    self.camera = saved.camera
    self.previewCard.isHidden = !saved.showsPreview
    self.addressCard.isHidden = saved.showsPreview
    self.map.apply(self.content)
    self.renderLocateButton()
    self.moveCamera()
  }

  /// 조준점 아이콘의 색과 화면 읽기용 상태를 내 위치 보기와 일치시킨다.
  private func renderLocateButton() {
    /// 내 위치를 중심으로 보는 동안 켜지는 상태다.
    let active = self.viewModel.savedRouteView != nil
    self.locateButton.configuration?.baseForegroundColor = active ? .systemBlue : .black
    self.locateButton.accessibilityLabel = "내 위치 보기"
    self.locateButton.accessibilityValue = active ? "켬" : "끔"
    self.locateButton.accessibilityHint = active ? "이전 경로로 돌아갑니다." : "현재 위치를 표시합니다."
  }

  /// 출발지를 다시 확인하고 동일한 미리보기 경로가 있으면 지도에 함께 전달한다.
  @IBAction private func startDirections() {
    self.view.endEditing(true)
    guard let onStartGuidance = self.onStartGuidance else { return }
    self.restoreRouteView()
    /// 상세에서 넘겨받은 주소는 미리보기 조회가 끝나기 전에도 사용할 수 있다.
    let address = self.destinationField.text?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    self.performRequest(indicator: self.startButton) {
      do {
        /// 출발지는 기기 위치를 사용하고 목적지는 미리보기 좌표를 우선한다.
        let (origin, destination) = try await self.viewModel.guidanceEndpoints(
          preview: self.preview?.destination,
          address: address
        )
        try Task.checkCancellation()
        /// 출발지가 달라진 경우에는 메인 지도에서 새 경로를 조회한다.
        let route = self.preview.flatMap { preview in
          preview.origin == origin && preview.destination == destination ? preview.route : nil
        }
        onStartGuidance(origin, destination, route)
      } catch WalkingDirectionsViewModel.InputError.choose(let field, let candidates) {
        try Task.checkCancellation()
        self.choose(field: field, candidates: candidates, zoomToOrigin: false, start: true)
      }
    }
  }

  /// 출발지 확대를 끝내고 입력란과 도보 경로 전체를 다시 표시합니다.
  @IBAction private func closePreview() {
    guard !self.previewCard.isHidden else { return }
    self.cancelRequest()
    self.previewCard.isHidden = true
    self.addressCard.isHidden = false
    self.showOverview()
  }

  /// 이미 표시한 경로가 있으면 다시 조회하지 않고 출발지를 확대합니다.
  @IBAction private func previewDirections() {
    self.restoreRouteView()
    /// 조회에 성공한 기존 도보 경로입니다.
    if let route = self.content.route, route.points != nil {
      self.showPreview(at: route.origin)
    } else {
      self.loadRoute(zoomToOrigin: true)
    }
  }

  /// 위치를 확인하면 두 핀을 먼저 표시하고 도보 경로를 받아 선을 연결합니다.
  ///
  /// - Parameter zoomToOrigin: 조회 후 출발지 중심의 미리보기를 열지 나타냅니다.
  private func loadRoute(zoomToOrigin: Bool) {
    /// 공백을 제외한 출발지입니다.
    let from = self.originField.text?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    /// 공백을 제외한 목적지입니다.
    let to = self.destinationField.text?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    self.performRequest(indicator: self.previewButton) {
      do {
        /// 입력한 출발지의 좌표와 도착 장소입니다.
        let (origin, destination) = try await self.viewModel.endpoints(from: from, to: to)
        try Task.checkCancellation()
        self.preview = nil
        self.content.markers = []
        if self.viewModel.usesCurrentLocation(from) {
          self.content.currentLocation = origin
        }
        self.content.route = MapRoutePath(
          origin: origin,
          destination: destination.coordinate,
          points: nil
        )
        self.map.apply(self.content)

        /// 두 지점 사이의 실제 도보 경로입니다.
        let route: WalkingRoute
        do {
          route = try await self.viewModel.routeService.route(
            from: origin,
            to: destination.coordinate
          )
        } catch {
          try Task.checkCancellation()
          self.showOverview()
          throw error
        }
        try Task.checkCancellation()
        self.preview = (origin, destination, route)
        self.content.route?.points = route.coordinates
        self.map.apply(self.content)
        self.previewOrigin.text = from
        /// 경로 전체의 예상 도보 시간입니다.
        let time = PlaceFormatters.walkingDurationText(seconds: route.expectedTravelTimeSeconds)
        /// 직선거리와 구분한 실제 도보 거리입니다.
        let distance = PlaceFormatters.distanceText(meters: route.distanceMeters)
        self.previewSummary.text = "\(time) · \(distance)"
        if zoomToOrigin {
          self.showPreview(at: origin)
        } else {
          self.showOverview()
        }
      } catch WalkingDirectionsViewModel.InputError.choose(let field, let candidates) {
        try Task.checkCancellation()
        self.choose(field: field, candidates: candidates, zoomToOrigin: zoomToOrigin)
      }
    }
  }

  /// 입력 카드와 지도 버튼을 피해 양쪽 핀과 경로의 굴곡까지 한 화면에 담습니다.
  private func showOverview() {
    /// 조회 중에도 두 끝점의 좌표를 제공하는 경로입니다.
    guard let route = self.content.route else { return }
    self.view.layoutIfNeeded()
    /// 지도 좌표계에서 확대 버튼이 차지하는 영역이다.
    let buttonFrame = self.zoomInButton.convert(self.zoomInButton.bounds, to: self.mapView)
    /// 출발지와 도착지를 포함해 북쪽을 위로 둔 경로 범위를 구한다.
    let viewport = WalkingViewport(
      origin: route.origin,
      destination: route.destination,
      points: route.points ?? [],
      size: self.mapView.bounds.size,
      top: self.addressCard.frame.maxY + 64,
      bottom: self.mapView.bounds.height - self.routePanel.frame.minY + 24,
      side: 32,
      controlsWidth: max(0, self.mapView.bounds.maxX - buttonFrame.minX)
    )
    self.map.fit(viewport)
  }

  /// 출발지 주변의 도로가 보이도록 지도를 확대하고 요약 카드를 엽니다.
  ///
  /// - Parameter origin: 미리보기에서 화면 중앙에 표시할 출발 좌표입니다.
  private func showPreview(at origin: Coordinate) {
    self.addressCard.isHidden = true
    self.previewCard.isHidden = false
    self.camera = MapCamera(
      center: origin,
      zoomLevel: 18,
      rotation: self.camera.rotation
    )
    self.moveCamera()
  }

  /// 같은 이름의 여러 장소 중 실제로 사용할 위치를 선택합니다.
  ///
  /// - Parameters:
  ///   - field: 후보를 반영할 입력란입니다.
  ///   - candidates: 검색된 장소 목록입니다.
  ///   - zoomToOrigin: 선택 후 출발지를 확대할지 나타냅니다.
  ///   - start: 선택 직후 안내를 시작할지 나타낸다.
  private func choose(
    field: WalkingDirectionsViewModel.Field,
    candidates: [Place],
    zoomToOrigin: Bool,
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
          /// 사용자가 선택한 위치를 표시할 입력란입니다.
          let input = field == .origin ? self.originField : self.destinationField
          input?.text = place.name
          if start {
            self.startDirections()
          } else {
            self.loadRoute(zoomToOrigin: zoomToOrigin)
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

  /// 조회가 끝나면 진행 표시를 지우고 버튼을 복구합니다.
  private func finishRequest() {
    self.request = nil
    self.locateButton.configuration?.showsActivityIndicator = false
    self.locateButton.isEnabled = true
    self.startButton.configuration?.showsActivityIndicator = false
    self.startButton.isEnabled = self.onStartGuidance != nil
    self.previewButton.configuration?.showsActivityIndicator = false
    self.previewButton.isEnabled = true
  }

  /// 입력이 바뀌거나 화면을 닫으면 이전 요청의 결과를 무시합니다.
  ///
  /// - Parameters:
  ///   - indicator: 진행 상태를 표시할 버튼입니다.
  ///   - work: 현재 위치 확인이나 경로 조회를 수행하는 작업입니다.
  private func performRequest(
    indicator: UIButton? = nil,
    _ work: @escaping () async throws -> Void
  ) {
    self.view.endEditing(true)
    self.cancelRequest()
    self.locateButton.isEnabled = false
    indicator?.configuration?.showsActivityIndicator = true
    self.startButton.isEnabled = self.onStartGuidance != nil && indicator !== self.startButton
    self.previewButton.isEnabled = false
    self.request = Task {
      defer {
        if !Task.isCancelled { self.finishRequest() }
      }
      do {
        try await work()
      } catch {
        guard !Task.isCancelled else { return }
        switch error {
        case WalkingDirectionsViewModel.InputError.notFound(let field):
          self.showMessage("\(field.rawValue) 주소나 장소명을 확인해 주세요.")
        case let location as LocationError:
          self.showLocationProblem(location, indicator: indicator)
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
  private func showLocationProblem(_ error: LocationError, indicator: UIButton?) {
    /// 권한 상태에 따라 가능한 작업을 제공하는 경고 창이다.
    let alert = UIAlertController(
      title: error.userMessage,
      message: "현재 위치에서 도보 경로를 찾으려면 위치 접근이 필요해요.",
      preferredStyle: .alert
    )
    if error == .denied {
      alert.addAction(
        UIAlertAction(title: "설정 열기", style: .default) { _ in
          guard let url = URL(string: UIApplication.openSettingsURLString) else { return }
          UIApplication.shared.open(url)
        }
      )
    } else if error == .unavailable {
      alert.addAction(
        UIAlertAction(title: "현재 위치 다시 확인", style: .default) {
          [weak self] _ in
          if indicator === self?.locateButton {
            self?.locate()
          } else if indicator === self?.startButton {
            self?.startDirections()
          } else {
            self?.fillCurrentAddress()
            self?.loadRoute(zoomToOrigin: false)
          }
        }
      )
    }
    alert.addAction(UIAlertAction(title: "닫기", style: .cancel))
    self.present(alert, animated: true)
  }

  /// 기능 안내나 지도 조회 오류를 확인 창으로 표시합니다.
  ///
  /// - Parameter message: 사용자에게 표시할 안내입니다.
  private func showMessage(_ message: String) {
    /// 확인 버튼으로 닫는 안내 창입니다.
    let alert = UIAlertController(title: message, message: nil, preferredStyle: .alert)
    alert.addAction(UIAlertAction(title: "확인", style: .default))
    self.present(alert, animated: true)
  }
}

/// 출발지와 도착지의 직접 편집을 차단하고 자동으로 채운 주소를 유지합니다.
extension WalkingDirectionsViewController: UITextFieldDelegate {
  /// 키보드 입력, 삭제 또는 붙여넣기로 주소를 변경하려 하면 준비 중임을 알립니다.
  ///
  /// - Parameters:
  ///   - textField: 사용자가 수정하려는 출발지 또는 도착지 입력란입니다.
  ///   - ranges: 변경하려는 문자열 범위입니다.
  ///   - string: 선택한 범위에 삽입할 문자열입니다.
  /// - Returns: 기존 주소를 유지하기 위해 항상 false를 반환합니다.
  func textField(
    _ textField: UITextField,
    shouldChangeCharactersInRanges ranges: [NSValue],
    replacementString string: String
  ) -> Bool {
    self.showEditingUnavailable()
    return false
  }

  /// 입력란의 지우기 버튼에도 동일한 안내를 표시합니다.
  ///
  /// - Parameter textField: 지우기 버튼을 누른 입력란입니다.
  /// - Returns: 기존 주소를 지우지 않도록 항상 false를 반환합니다.
  func textFieldShouldClear(_ textField: UITextField) -> Bool {
    self.showEditingUnavailable()
    return false
  }
}

/// 지도 이동과 탭을 길안내 화면에 반영합니다.
extension WalkingDirectionsViewController: MapDisplayingDelegate {
  /// 미리보기에서는 사용자가 지도를 자유롭게 움직일 수 있다.
  ///
  /// - Parameter map: 사용자가 조작한 지도다.
  func mapDisplayWillMoveByUser(_ map: MapDisplaying) {}

  /// 지도가 준비되면 현재 확대 단계를 반영합니다.
  ///
  /// - Parameter map: 준비된 지도입니다.
  func mapDisplayDidBecomeReady(_ map: MapDisplaying) {
    self.renderZoomButtons()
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
    self.showMessage(message)
  }
}

/// 길찾기 화면에서 사용하는 색상 모음입니다.
enum DirectionsPalette {
  /// 안내 시작 버튼과 경로에 사용하는 녹색입니다.
  static let buttonGreen = UIColor(red: 0.29, green: 0.45, blue: 0.14, alpha: 1)
  /// 화면 모드에 맞춰 조정하는 미리보기 글자와 테두리 색상입니다.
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
