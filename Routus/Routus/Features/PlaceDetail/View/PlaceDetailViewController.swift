import UIKit

/// 장소 상세 정보를 표시하고 즐겨찾기와 길찾기 요청을 전달합니다.
final class PlaceDetailViewController: UIViewController {
  /// 상세를 닫으면 함께 취소할 출발지 확인 작업이다.
  let originRequest = WalkingOriginRequest()
  /// 현재 탭에서 길찾기 진입과 안내 시작을 준비하는 객체다.
  weak var walkingCoordinator: MainMapCoordinator?
  /// 지도와 공유하는 위치 서비스다.
  var originService: LocationService?
  /// 길찾기 진입 전까지 상세에서 보관하는 지도다.
  var preparedWalkingMap: MapDisplaying?

  /// 상세 내용을 세로로 스크롤하는 뷰입니다.
  @IBOutlet private weak var scrollView: UIScrollView!
  /// 대표 사진이나 방문 목적별 기본 이미지를 표시합니다.
  @IBOutlet private weak var heroImageView: PlaceDetailPhotoView!
  /// 사진 위 버튼이 잘 보이도록 그라데이션을 담는 뷰입니다.
  @IBOutlet private weak var heroFadeView: UIView!

  /// 이전 화면으로 돌아가는 버튼입니다.
  @IBOutlet private weak var backButton: UIButton!
  /// 선택한 장소를 즐겨찾기에 저장하는 버튼입니다.
  @IBOutlet private weak var favoriteButton: PlaceDetailHeaderButton!
  /// 선택한 장소까지 도보 길찾기를 요청하는 버튼입니다.
  @IBOutlet private weak var routeButton: UIButton!

  /// 장소 이름을 표시합니다.
  @IBOutlet private weak var placeNameLabel: UILabel!
  /// 평점과 리뷰 수를 표시합니다.
  @IBOutlet private weak var ratingLabel: UILabel!
  /// 장소의 분류를 표시합니다.
  @IBOutlet private weak var categoryLabel: UILabel!
  /// 장소 소개를 표시합니다.
  @IBOutlet private weak var summaryView: PlaceSummaryView!
  /// 장소의 주소를 표시합니다.
  @IBOutlet private weak var addressLabel: UILabel!
  /// 영업시간을 표시합니다.
  @IBOutlet private weak var openingHoursLabel: UILabel!
  /// 1인당 가격을 표시합니다.
  @IBOutlet private weak var priceLabel: UILabel!
  /// 거리를 알 수 없으면 숨기는 직선거리 행입니다.
  @IBOutlet private weak var distanceRow: UIStackView!
  /// 검색 기준점에서 장소까지의 직선거리를 표시합니다.
  @IBOutlet private weak var distanceLabel: UILabel!

  /// 미니 지도만 다시 불러오는 버튼이다.
  @IBOutlet private weak var mapRetryButton: UIButton!
  /// 미니 지도와 위치 안내를 담는 영역입니다.
  @IBOutlet private weak var mapContainer: UIView!
  /// 지도를 표시할 수 없을 때 안내 문구를 담는 영역입니다.
  @IBOutlet private weak var mapPlaceholder: UIStackView!
  /// 지도 조회 진행 상태나 실패 이유를 표시합니다.
  @IBOutlet private weak var mapMessageLabel: UILabel!
  /// 지도 중심에 표시할 카테고리별 장소 핀이다.
  @IBOutlet private weak var mapPin: UIImageView!
  /// 핀 끝을 지도 중심에 맞추는 아래쪽 여백 제약이다.
  @IBOutlet private weak var mapPinBottom: NSLayoutConstraint!
  /// 핀과 오류 안내 뒤에 조작할 수 없는 지도만 연결한다.
  @IBOutlet private weak var mapHostView: UIView!

  /// 현재 화면에 적용한 장소와 표시 상태입니다.
  private var viewModel: PlaceDetailViewModel?

  /// 선택한 장소의 저장을 요청하고 실패 시 오류를 전달하는 함수입니다.
  private var onToggleFavorite: ((PlaceDetail) throws -> Bool)?
  /// 저장과 취소 결과를 짧게 표시합니다.
  private let favoriteToast = FavoriteToast()
  /// 선택한 목적지까지 도보 길찾기를 요청하는 함수입니다.
  private var onStartWalkingRoute: ((PlaceDetail) -> Void)?

  /// 이전 지도 응답이 새 장소를 덮어쓰지 않도록 취소할 수 있는 조회 작업입니다.
  private var mapTask: Task<Void, Never>?
  /// 일반 상세 전용 지도 객체를 생성하는 함수다.
  var makeMapDisplay: () -> MapDisplaying = { AppDependencies.makeDefaultMapDisplay() }
  /// 길찾기 사전 준비용 지도와 독립된 미니 지도다.
  private var miniMap: MapDisplaying?
  /// 지도가 준비되기까지 기다리는 작업이다.
  private var mapTimeout: Task<Void, Never>?
  /// 화면에 나타난 동안에만 지도를 활성화한다.
  private var isMapVisible = false
  /// 지도 준비 완료 전에는 장소 핀을 표시하지 않는다.
  private var isWaitingForMap = false

  /// 상세 화면을 떠날 때 복원할 내비게이션 바의 숨김 상태입니다.
  private var wasNavigationBarHidden: Bool?
  /// 대표 사진 상단을 어둡게 만드는 그라데이션 레이어입니다.
  private let heroFade = CAGradientLayer()

  /// 사진 위에 밝은 상태 표시줄을 사용합니다.
  override var preferredStatusBarStyle: UIStatusBarStyle { .lightContent }

  /// 상세 화면으로 이동할 때 하단 탭을 숨기도록 설정합니다.
  override func awakeFromNib() {
    super.awakeFromNib()
    self.hidesBottomBarWhenPushed = true
  }

  /// 화면을 꾸미고 전달받은 장소를 표시합니다.
  ///
  /// 장소가 전달되지 않은 경우 첫 번째 샘플을 표시합니다.
  override func viewDidLoad() {
    super.viewDidLoad()
    self.styleScreen()
    /// 화면을 단독으로 열었을 때 사용할 첫 번째 샘플입니다.
    if self.viewModel == nil, let sample = samplePlaces.first {
      self.viewModel = PlaceDetailViewModel(place: sample)
    }
    self.render()
  }

  /// 내비게이션 바와 뒤로 가기를 설정하고 허용된 기기에서 출발지를 준비한다.
  ///
  /// - Parameter animated: 화면 전환에 애니메이션을 적용할지 나타냅니다.
  override func viewWillAppear(_ animated: Bool) {
    super.viewWillAppear(animated)
    self.prepareWalkingOrigin()
    /// 현재 화면의 내비게이션 바를 관리하는 컨트롤러입니다.
    if let navigationController = self.navigationController {
      self.wasNavigationBarHidden = navigationController.isNavigationBarHidden
      navigationController.setNavigationBarHidden(true, animated: animated)
    }
    self.backButton.isUserInteractionEnabled = self.canGoBack
    self.backButton.accessibilityElementsHidden = !self.canGoBack
    self.backButton.alpha = self.canGoBack ? 1 : 0.65
  }

  /// 미니 지도를 재개하고 다음 길찾기 화면의 지도 엔진을 준비한다.
  ///
  /// - Parameter animated: 화면 전환에 애니메이션을 적용했는지 나타낸다.
  override func viewDidAppear(_ animated: Bool) {
    super.viewDidAppear(animated)
    self.isMapVisible = true
    self.activateMiniMap()
    self.prepareWalkingMap()
  }

  /// 출발지 확인을 취소하고 상세 진입 전 내비게이션 바 상태를 복원합니다.
  ///
  /// - Parameter animated: 화면 전환에 애니메이션을 적용할지 나타냅니다.
  override func viewWillDisappear(_ animated: Bool) {
    super.viewWillDisappear(animated)
    self.cancelWalkingOrigin()
    /// 진입 시 저장한 내비게이션 바의 숨김 상태입니다.
    if !(self.navigationController?.topViewController is WalkingDirectionsViewController),
      let wasNavigationBarHidden = self.wasNavigationBarHidden {
      self.navigationController?.setNavigationBarHidden(wasNavigationBarHidden, animated: animated)
    }
  }

  /// 다른 화면에서는 지도를 멈추고 상세를 닫으면 진행 중인 조회도 취소한다.
  ///
  /// - Parameter animated: 화면을 닫을 때 애니메이션을 사용했는지 나타낸다.
  override func viewDidDisappear(_ animated: Bool) {
    super.viewDidDisappear(animated)
    self.isMapVisible = false
    self.mapTimeout?.cancel()
    self.miniMap?.setActive(false)
    if self.isMovingFromParent || self.isBeingDismissed
      || self.navigationController?.isBeingDismissed == true {
      self.heroImageView.cancelLoading()
      self.clearMiniMap()
    }
  }

  /// 사진 영역 크기에 맞춰 그라데이션 범위를 갱신합니다.
  override func viewDidLayoutSubviews() {
    super.viewDidLayoutSubviews()
    self.heroFade.frame = self.heroFadeView.bounds
  }

  /// 검색 결과를 상세 화면에 표시하고 저장과 길찾기에 원본 장소를 전달합니다.
  ///
  /// - Parameters:
  ///   - place: 검색 또는 즐겨찾기에서 선택한 장소입니다.
  ///   - isFavorite: 이미 즐겨찾기에 저장한 장소인지 나타냅니다.
  ///   - onToggleFavorite: 원본 장소의 저장 여부를 전환하고 새 상태를 반환합니다.
  ///   - onStartWalkingRoute: 원본 장소까지 도보 길찾기를 요청하는 함수입니다.
  func configure(
    with place: Place,
    isFavorite: Bool = false,
    onToggleFavorite: @escaping (Place) throws -> Bool,
    onStartWalkingRoute: @escaping (Place) -> Void
  ) {
    self.configure(
      with: PlaceDetailViewModel(
        place: PlaceDetail(place),
        distanceMeters: place.distanceMeters,
        coordinate: (place.coordinate.latitude, place.coordinate.longitude),
        isFavorite: isFavorite
      ),
      onToggleFavorite: { _ in try onToggleFavorite(place) },
      onStartWalkingRoute: { _ in onStartWalkingRoute(place) }
    )
  }

  /// 지도나 즐겨찾기에서 선택한 장소와 화면 동작을 전달합니다.
  ///
  /// - Parameters:
  ///   - viewModel: 상세 화면에 표시할 장소와 상태입니다.
  ///   - onToggleFavorite: 장소의 저장 여부를 전환하고 새 상태를 반환합니다.
  ///   - onStartWalkingRoute: 길찾기 요청을 처리하며 생략하면 길안내 입력 화면을 직접 엽니다.
  func configure(
    with viewModel: PlaceDetailViewModel,
    onToggleFavorite: ((PlaceDetail) throws -> Bool)? = nil,
    onStartWalkingRoute: ((PlaceDetail) -> Void)? = nil
  ) {
    self.viewModel = viewModel
    self.onToggleFavorite = onToggleFavorite
    self.onStartWalkingRoute = onStartWalkingRoute
    if self.isViewLoaded {
      self.render()
    }
  }

  // MARK: - Appearance

  /// 지도와 사진 위 버튼, 길찾기 버튼의 모양을 설정합니다.
  private func styleScreen() {
    self.scrollView.contentInsetAdjustmentBehavior = .never
    self.mapContainer.layer.cornerRadius = 15
    self.mapContainer.clipsToBounds = true
    self.mapContainer.backgroundColor = UIColor { traits in
      if traits.userInterfaceStyle == .dark {
        return UIColor(red: 0.18, green: 0.22, blue: 0.17, alpha: 1)
      }
      return UIColor(red: 0.91, green: 0.93, blue: 0.85, alpha: 1)
    }

    self.heroFade.colors = [UIColor.black.withAlphaComponent(0.55).cgColor, UIColor.clear.cgColor]
    self.heroFade.locations = [0, 0.49]
    self.heroFadeView.layer.addSublayer(self.heroFade)

    self.backButton.accessibilityLabel = "뒤로"
    self.placeNameLabel.accessibilityTraits.insert(.header)
    self.placeNameLabel.font = UIFontMetrics(forTextStyle: .title1).scaledFont(
      for: AppFont.font(size: 30, weight: .bold)
    )
  }

  /// 장소 정보와 접근성 문구를 갱신하고 사진과 지도 조회를 시작합니다.
  private func render() {
    /// 화면에 반영할 상세 상태입니다.
    guard let viewModel = self.viewModel else { return }

    /// 상세 문구와 대표 사진을 표시할 장소입니다.
    let place = viewModel.place
    self.placeNameLabel.lineBreakStrategy = [.hangulWordPriority, .pushOut]
    self.placeNameLabel.text = place.name
    self.ratingLabel.text = viewModel.ratingText
    self.categoryLabel.text = "·  \(place.category)"
    self.summaryView.configure(text: viewModel.displayText(place.details?.summary))
    self.addressLabel.text = viewModel.displayText(place.details?.address)
    self.openingHoursLabel.text = viewModel.displayText(place.details?.openingHoursText)
    self.priceLabel.text = viewModel.priceText
    self.distanceLabel.text = viewModel.distanceText
    self.distanceRow.isHidden = viewModel.distanceText == nil
    self.addressLabel.accessibilityLabel = "주소, \(self.addressLabel.text ?? "")"

    /// 화면 읽기 기능으로 안내할 영업시간입니다.
    let openingHours = self.openingHoursLabel.text ?? ""
    self.openingHoursLabel.accessibilityLabel = "영업시간, \(openingHours)"
    self.ratingLabel.accessibilityLabel = "평점, \(viewModel.ratingText)"
    self.favoriteButton.showFavorite(isSaved: viewModel.isFavorite)
    self.heroImageView.configure(
      name: place.name,
      category: place.category,
      url: place.details?.imageURL,
      defaultAsset: place.purpose?.imageAssetName ?? "PlaceDetailRest"
    )
    self.renderMap(for: viewModel)
  }

  /// 이전 요청이 실패한 경우 현재 장소의 지도만 다시 요청한다.
  @IBAction private func retryMiniMap() {
    guard !self.mapRetryButton.isHidden, let viewModel = self.viewModel else { return }

    self.renderMap(for: viewModel)
  }

  /// 이전 지도 요청을 취소하고 좌표 또는 주소로 미니 지도를 표시합니다.
  ///
  /// - Parameter viewModel: 지도 중심과 핀 종류를 결정하는 장소 정보입니다.
  private func renderMap(for viewModel: PlaceDetailViewModel) {
    self.clearMiniMap()
    self.mapRetryButton.isHidden = true
    self.mapPlaceholder.isHidden = false
    /// 좌표가 없는 경우에만 사용할 장소 주소다.
    let address = viewModel.place.details?.address?.trimmingCharacters(in: .whitespacesAndNewlines)
    /// 동 중심을 제외한 원본 장소 좌표다.
    let coordinate = viewModel.destinationCoordinate
    guard
      coordinate?.isRoutePoint == true || address?.isEmpty == false
    else {
      self.mapMessageLabel.text = "위치 정보 없음"
      return
    }

    self.mapMessageLabel.text = "카카오맵 불러오는 중…"

    /// 지도 배경과 독립적으로 기존 상세 핀과 앵커를 유지한다.
    let marker = MapMarkerImageFactory.placeMarker(
      pin: MapPlacePin(category: viewModel.place.category),
      style: .detail
    )

    self.mapPin.image = marker.image
    self.mapPinBottom.constant = marker.image.size.height * (1 - marker.anchor.y)
    /// 지도 접근성 설명에 사용할 장소 이름이다.
    let name = viewModel.place.name
    self.mapTask = Task { [weak self] in
      do {
        /// 장소 좌표 또는 주소로 확인한 지도 중심이다.
        let location = try await PlaceMapLocationResolver().resolve(
          coordinate: coordinate,
          address: address
        )

        try Task.checkCancellation()

        guard let self else { return }
        guard
          let location
        else {
          self.mapMessageLabel.text = "주소 위치를 찾지 못했어요."
          return
        }

        self.viewModel?.place.latitude = location.center.latitude
        self.viewModel?.place.longitude = location.center.longitude
        self.viewModel?.place.isApproximateLocation = location.isApproximate
        /// 행정구역 중심과 실제 장소를 구분하는 설명이다.
        let caption = location.isApproximate ? "\(name) · 동 중심" : name
        self.mapHostView.accessibilityLabel = "\(caption) 주변 카카오맵"
        self.attachMiniMap(at: location.center)
      } catch {
        guard !Task.isCancelled else { return }

        self?.showMapRetry()
      }
    }
  }

  /// 새 지도 배경에 기존 핀의 중심을 맞춘다.
  ///
  /// - Parameter center: 지도 중앙에 표시할 좌표다.
  private func attachMiniMap(at center: Coordinate) {
    /// 일반 상세 전용으로 새로 만든 지도다.
    let map = self.makeMapDisplay()
    guard
      !(map is UnavailableMapDisplay)
    else {
      self.mapMessageLabel.text = "카카오맵을 불러오지 못했어요."
      return
    }

    self.miniMap = map
    self.isWaitingForMap = true
    self.mapHostView.isAccessibilityElement = true
    map.delegate = self
    map.attach(to: self.mapHostView)
    map.moveCamera(
      to: MapCamera(center: center, zoomLevel: MapCamera.defaultZoomLevel),
      animated: false
    )
    self.activateMiniMap()
  }

  /// 화면에 보이는 동안 지도 준비를 최대 15초 기다린다.
  private func activateMiniMap() {
    guard self.isMapVisible, let map = self.miniMap else { return }

    map.setActive(true)
    self.mapTimeout?.cancel()
    guard self.isWaitingForMap else { return }

    self.mapTimeout = Task { [weak self] in
      do {
        try await Task.sleep(for: .seconds(15))
      } catch {
        return
      }

      guard let self, self.isWaitingForMap, self.isMapVisible else { return }

      self.showMapRetry()
    }
  }

  /// 이전 주소와 지도 이벤트를 끊고 배경만 제거한다.
  private func clearMiniMap() {
    self.mapTask?.cancel()
    self.mapTimeout?.cancel()
    self.isWaitingForMap = false
    self.miniMap?.delegate = nil
    self.miniMap?.setActive(false)
    self.miniMap = nil
    self.mapHostView.subviews.forEach { $0.removeFromSuperview() }
    self.mapHostView.isHidden = true
    self.mapPin.isHidden = true
  }

  /// 사진과 길찾기 상태를 유지하면서 지도만 다시 요청할 수 있게 한다.
  private func showMapRetry() {
    self.clearMiniMap()
    self.mapPlaceholder.isHidden = true
    self.mapRetryButton.isHidden = false
  }

  // MARK: - Actions

  /// 지도와 연결된 상세 및 단독 상세의 길찾기 전환을 준비한다.
  ///
  /// - Parameters:
  ///   - segue: 길찾기 화면으로의 전환이다.
  ///   - sender: 공통 진입 정보 또는 단독 실행 시의 출발 좌표다.
  override func prepare(for segue: UIStoryboardSegue, sender: Any?) {
    super.prepare(for: segue, sender: sender)
    guard
      segue.identifier == self.walkingSegueID,
      let editor = segue.destination as? WalkingDirectionsViewController
    else {
      return
    }

    if let preview = sender as? WalkingRoutePreview {
      self.walkingCoordinator?.configureWalkingDirections(
        editor,
        preview: preview,
        map: self.takeWalkingMap(),
        from: self.navigationController
      )
    } else if let origin = sender as? Coordinate, let detail = self.viewModel {
      editor.initialOrigin = origin
      MainMapCoordinator.prepareStandaloneDirections(
        editor,
        detail: detail,
        map: self.takeWalkingMap()
      )
    }
  }

  /// 이전 화면으로 돌아가거나 모달을 닫을 수 있는지 나타냅니다.
  private var canGoBack: Bool {
    /// 이전 화면이 있는지 확인할 내비게이션 컨트롤러입니다.
    if let navigationController = self.navigationController,
      navigationController.viewControllers.first !== self {
      return true
    }
    return self.presentingViewController != nil
  }

  /// 이전 화면으로 돌아가거나 별도로 열린 상세 화면을 닫습니다.
  @IBAction private func goBack() {
    /// 현재 상세 화면을 탐색 목록에서 제거할 컨트롤러입니다.
    if let navigationController = self.navigationController,
      navigationController.viewControllers.first !== self {
      navigationController.popViewController(animated: true)
    } else if self.presentingViewController != nil {
      self.dismiss(animated: true)
    }
  }

  /// 현재 장소의 이름과 확인된 위치 정보를 공유한다.
  ///
  /// - Parameter sender: 공유 창을 여는 버튼이다.
  @IBAction private func sharePlace(_ sender: UIButton) {
    guard let viewModel = self.viewModel else { return }

    /// 현재 위치나 개인 추천 사유를 포함하지 않는 공유 정보다.
    let content = PlaceShareContent(
      name: viewModel.place.name,
      address: viewModel.place.details?.address,
      coordinate: viewModel.destinationCoordinate
    )

    MainMapCoordinator.presentPlaceShare(content, from: self, source: sender)
  }

  /// 즐겨찾기 변경에 성공하면 하트를 갱신하고 진동과 안내를 제공합니다.
  @IBAction private func saveFavorite() {
    /// 즐겨찾기에 저장할 장소입니다.
    guard let place = self.viewModel?.place else { return }

    /// 호출한 화면에서 전달한 저장 상태 전환 함수입니다.
    guard
      let onToggleFavorite = self.onToggleFavorite
    else {
      self.showMessage("지금은 즐겨찾기를 변경할 수 없어요.")
      return
    }

    do {
      /// 상태 전환 후 실제로 저장되어 있는지 나타냅니다.
      let isSaved = try onToggleFavorite(place)
      self.viewModel?.isFavorite = isSaved
      self.favoriteButton.showFavorite(isSaved: isSaved)
      self.favoriteToast.show(saved: isSaved, in: self.view, feedbackView: self.favoriteButton)
    } catch {
      self.showMessage("즐겨찾기를 변경하지 못했어요. 다시 시도해 주세요.")
    }
  }

  /// 하단 길찾기 버튼을 누르면 출발지를 확인한 뒤 길찾기를 연다.
  @IBAction private func startWalkingRoute() {
    /// 현재 상세 화면에서 선택한 목적지입니다.
    guard let place = self.viewModel?.place else { return }
    /// 메인 지도에서 처리할 길찾기 요청입니다.
    guard
      let onStartWalkingRoute = self.onStartWalkingRoute
    else {
      self.confirmWalkingOrigin { [weak self] origin in
        guard let self else { return }

        self.performSegue(withIdentifier: self.walkingSegueID, sender: origin)
      }
      return
    }

    onStartWalkingRoute(place)
  }

  /// 확인 버튼이 있는 안내 창을 표시합니다.
  ///
  /// - Parameter message: 안내 창의 제목으로 표시할 문구입니다.
  private func showMessage(_ message: String) {
    /// 현재 화면 위에 표시할 안내 창입니다.
    let alert = UIAlertController(title: message, message: nil, preferredStyle: .alert)
    alert.addAction(UIAlertAction(title: "확인", style: .default))
    self.present(alert, animated: true)
  }
}

/// 길찾기 버튼에 출발지 확인 상태를 표시한다.
extension PlaceDetailViewController: WalkingOriginPresenting {
  /// 출발지 확인 후 실행할 스토리보드 전환 식별자다.
  var walkingSegueID: String {
    return "ShowWalkingDirections"
  }

  /// 현재 위치 확인 중 진행 표시를 붙일 버튼이다.
  var originButton: UIButton {
    return self.routeButton
  }
}

/// 조작을 받지 않는 일반 상세 지도에서 현재 엔진의 준비와 실패만 반영한다.
extension PlaceDetailViewController: MapDisplayingDelegate {
  /// 지도 배경이 준비된 뒤 상세 핀과 함께 표시한다.
  ///
  /// - Parameter map: 준비가 끝난 지도다.
  func mapDisplayDidBecomeReady(_ map: MapDisplaying) {
    guard map === self.miniMap else { return }

    self.mapTimeout?.cancel()
    self.isWaitingForMap = false
    self.mapPlaceholder.isHidden = true
    self.mapHostView.isHidden = false
    self.mapPin.isHidden = false
  }

  /// 현재 지도에서 발생한 오류에만 재시도를 제공한다.
  ///
  /// - Parameters:
  ///   - map: 실패한 지도다.
  ///   - message: 지도 엔진이 전달한 오류 설명이다.
  func mapDisplay(_ map: MapDisplaying, didFailWith message: String) {
    guard map === self.miniMap else { return }

    self.showMapRetry()
  }

  /// 상세에서는 다른 마커를 선택하지 않는다.
  ///
  /// - Parameters:
  ///   - map: 대상 지도다.
  ///   - id: 선택한 마커 식별자다.
  func mapDisplay(_ map: MapDisplaying, didTapMarkerWith id: String) {}

  /// 빈 영역 선택을 무시한다.
  ///
  /// - Parameter map: 대상 지도다.
  func mapDisplayDidTapBlankArea(_ map: MapDisplaying) {}

  /// 직접 이동을 처리하지 않는다.
  ///
  /// - Parameter map: 대상 지도다.
  func mapDisplayWillMoveByUser(_ map: MapDisplaying) {}

  /// 지도 이동으로 검색 기준점을 변경하지 않는다.
  ///
  /// - Parameters:
  ///   - map: 대상 지도다.
  ///   - camera: 이동 후의 지도 위치다.
  func mapDisplay(_ map: MapDisplaying, didStopMovingCameraTo camera: MapCamera) {}
}

/// 상세 화면에서 즐겨찾기 안내를 상단 버튼 아래에 배치한다.
extension PlaceDetailViewController: ResultBannerPositioning {
  /// 사진 위에 고정된 즐겨찾기 버튼을 안내 위치의 기준으로 사용한다.
  var resultBannerReferenceView: UIView? {
    self.favoriteButton
  }
}
