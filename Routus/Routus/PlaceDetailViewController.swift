import UIKit

/// 선택한 장소와 상세 화면에 표시할 문구를 관리합니다.
struct PlaceDetailViewModel {
  /// 상세 정보를 표시하고 지도 조회 결과를 반영할 장소입니다.
  var place: PlaceDetail
  /// 검색 기준점부터 장소까지의 직선거리이며 단위는 미터입니다.
  var distanceMeters: Int? = nil
  /// 장소 정보보다 우선할 미니 지도 중심의 위도와 경도이며 단위는 도입니다.
  var coordinate: (latitude: Double, longitude: Double)? = nil
  /// 이 장소가 즐겨찾기에 저장되어 있는지 나타냅니다.
  var isFavorite = false

  /// 확인할 수 없는 정보에 사용하는 대체 문구입니다.
  let missingText = "정보 없음"
  /// 숫자를 한국어 표기 방식으로 표시하기 위한 지역 설정입니다.
  private let locale = Locale(identifier: "ko_KR")

  /// 상세에 전달된 좌표를 우선하고 행정 구역 중심은 목적지에서 제외한다.
  var destinationCoordinate: Coordinate? {
    if let point = self.coordinate {
      return Coordinate(latitude: point.latitude, longitude: point.longitude)
    }
    guard self.place.isApproximateLocation != true,
      let latitude = self.place.latitude, let longitude = self.place.longitude else { return nil }
    return Coordinate(latitude: latitude, longitude: longitude)
  }

  /// 상세의 장소 정보와 주소로 확인한 좌표를 하나의 목적지로 묶는다.
  ///
  /// - Parameter coordinate: 장소 또는 상세 주소에서 얻은 좌표다.
  /// - Returns: 안내할 장소의 이름과 주소를 유지한 목적지다.
  func destination(at coordinate: Coordinate) -> Place {
    return Place(
      id: self.place.id,
      name: self.place.name,
      category: self.place.category,
      coordinate: coordinate,
      distanceMeters: self.distanceMeters,
      details: self.place.details,
      recommendation: nil
    )
  }

  /// 평점과 리뷰 수 중 제공된 항목을 조합한 문구입니다.
  var ratingText: String {
    /// 소수점 아래 한 자리까지 표시한 평점입니다.
    let rating = self.place.details?.rating?.formatted(
      .number.precision(.fractionLength(1)).locale(self.locale)
    )
    /// 천 단위 구분 기호를 적용한 리뷰 수입니다.
    let reviewCount = self.place.details?.reviewCount?.formatted(.number.locale(self.locale))

    /// 평점과 리뷰 수가 모두 있을 때 함께 표시할 값입니다.
    if let rating, let reviewCount {
      return "\(rating) (리뷰 \(reviewCount)개)"
    }
    /// 리뷰 수 없이 표시할 평점입니다.
    if let rating {
      return rating
    }
    /// 평점 없이 표시할 리뷰 수입니다.
    if let reviewCount {
      return "리뷰 \(reviewCount)개"
    }
    return self.missingText
  }

  /// 무료 여부와 정보 누락을 구분해 표시한 1인 가격입니다.
  var priceText: String {
    /// 장소에서 제공한 1인당 가격이며 단위는 원입니다.
    guard let price = self.place.details?.priceKRWPerPerson else {
      return "1인 가격 · \(self.missingText)"
    }
    if price == 0 {
      return "1인 무료"
    }
    return "1인 \(price.formatted(.number.locale(self.locale)))원"
  }

  /// 거리에 따라 미터 또는 킬로미터로 표시한 직선거리입니다.
  var distanceText: String? {
    /// 단위를 선택할 기준이 되는 미터 단위 직선거리입니다.
    guard let distance = self.distanceMeters else { return nil }

    if distance < 1_000 {
      return "직선거리 \(distance.formatted(.number.locale(self.locale)))m"
    }
    /// 소수점 아래 최대 한 자리까지 표시한 킬로미터 단위 거리입니다.
    let kilometers = (Double(distance) / 1_000).formatted(
      .number.precision(.fractionLength(0...1)).locale(self.locale)
    )
    return "직선거리 \(kilometers)km"
  }

  /// 비어 있거나 공백뿐인 상세 정보를 대체 문구로 바꿉니다.
  ///
  /// - Parameter text: 장소에서 제공한 원문입니다.
  /// - Returns: 표시할 내용이 있으면 원문을, 없으면 정보 없음 문구를 반환합니다.
  func displayText(_ text: String?) -> String {
    /// 공백 외의 문자가 포함된 원문입니다.
    guard let text, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
      return self.missingText
    }
    return text
  }
}

/// 장소 상세 정보를 표시하고 즐겨찾기와 길찾기 요청을 전달합니다.
final class PlaceDetailViewController: UIViewController {
  /// 상세를 닫으면 함께 취소할 출발지 확인 작업이다.
  let originRequest = WalkingOriginRequest()
  /// 현재 탭에서 길찾기 진입과 안내 시작을 준비하는 객체다.
  weak var walkingCoordinator: MainMapCoordinator?
  /// 지도와 공유하는 위치 서비스다.
  var originService: LocationService?

  /// 상세 내용을 세로로 스크롤하는 뷰입니다.
  @IBOutlet private weak var scrollView: UIScrollView!
  /// 대표 사진이나 방문 목적별 기본 이미지를 표시합니다.
  @IBOutlet private weak var heroImageView: UIImageView!
  /// 사진 위 버튼이 잘 보이도록 그라데이션을 담는 뷰입니다.
  @IBOutlet private weak var heroFadeView: UIView!
  /// 대표 사진 아래의 상세 정보 영역입니다.
  @IBOutlet private weak var paperView: UIView!

  /// 이전 화면으로 돌아가는 버튼입니다.
  @IBOutlet private weak var backButton: UIButton!
  /// 선택한 장소를 즐겨찾기에 저장하는 버튼입니다.
  @IBOutlet private weak var favoriteButton: UIButton!
  /// 선택한 장소까지 도보 길찾기를 요청하는 버튼입니다.
  @IBOutlet private weak var routeButton: UIButton!

  /// 장소 이름을 표시합니다.
  @IBOutlet private weak var placeNameLabel: UILabel!
  /// 평점과 리뷰 수를 표시합니다.
  @IBOutlet private weak var ratingLabel: UILabel!
  /// 장소의 분류를 표시합니다.
  @IBOutlet private weak var categoryLabel: UILabel!
  /// 장소 소개를 표시합니다.
  @IBOutlet private weak var summaryLabel: UILabel!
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

  /// 미니 지도와 위치 안내를 담는 영역입니다.
  @IBOutlet private weak var mapContainer: UIView!
  /// 지도를 표시할 수 없을 때 안내 문구를 담는 영역입니다.
  @IBOutlet private weak var mapPlaceholder: UIStackView!
  /// 지도 조회 진행 상태나 실패 이유를 표시합니다.
  @IBOutlet private weak var mapMessageLabel: UILabel!
  /// 지도 중심에서 장소 말풍선을 여는 핀입니다.
  @IBOutlet private weak var mapPin: UIButton!
  /// 장소 이름과 길찾기 버튼을 담는 말풍선입니다.
  @IBOutlet private weak var mapCallout: UIStackView!
  /// 지도에 장소 이름과 대략적인 위치 여부를 표시합니다.
  @IBOutlet private weak var mapNameLabel: UILabel!
  /// 조회한 카카오 지도 이미지를 표시합니다.
  @IBOutlet private weak var mapImageView: UIImageView!

  /// 현재 화면에 적용한 장소와 표시 상태입니다.
  private var viewModel: PlaceDetailViewModel?

  /// 선택한 장소의 저장을 요청하고 실패 시 오류를 전달하는 함수입니다.
  private var onToggleFavorite: ((PlaceDetail) throws -> Bool)?
  /// 저장과 취소 결과를 짧게 표시합니다.
  private let favoriteToast = FavoriteToast()
  /// 선택한 목적지까지 도보 길찾기를 요청하는 함수입니다.
  private var onStartWalkingRoute: ((PlaceDetail) -> Void)?

  /// 장소가 바뀌면 취소할 대표 사진 다운로드 작업입니다.
  private var photoTask: Task<Void, Never>?
  /// 이전 지도 응답이 새 장소를 덮어쓰지 않도록 취소할 수 있는 조회 작업입니다.
  private var mapTask: Task<Void, Never>?
  /// 주소 검색과 미니 지도 조회에 공통 카카오 REST API 키를 사용하는 서비스입니다.
  private lazy var mapService = KakaoStaticMapService(apiKey: KakaoAPIKey.restAPIKey)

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

  /// 내비게이션 바를 숨기고 뒤로 가기 가능 여부를 반영합니다.
  ///
  /// - Parameter animated: 화면 전환에 애니메이션을 적용할지 나타냅니다.
  override func viewWillAppear(_ animated: Bool) {
    super.viewWillAppear(animated)
    /// 현재 화면의 내비게이션 바를 관리하는 컨트롤러입니다.
    if let navigationController = self.navigationController {
      self.wasNavigationBarHidden = navigationController.isNavigationBarHidden
      navigationController.setNavigationBarHidden(true, animated: animated)
    }
    self.backButton.isUserInteractionEnabled = self.canGoBack
    self.backButton.accessibilityElementsHidden = !self.canGoBack
    self.backButton.alpha = self.canGoBack ? 1 : 0.65
  }

  /// 출발지 확인을 취소하고 상세 진입 전 내비게이션 바 상태를 복원합니다.
  ///
  /// - Parameter animated: 화면 전환에 애니메이션을 적용할지 나타냅니다.
  override func viewWillDisappear(_ animated: Bool) {
    super.viewWillDisappear(animated)
    self.cancelWalkingOrigin()
    /// 진입 시 저장한 내비게이션 바의 숨김 상태입니다.
    if let wasNavigationBarHidden = self.wasNavigationBarHidden {
      self.navigationController?.setNavigationBarHidden(wasNavigationBarHidden, animated: animated)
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

  /// 화면 배경과 지도, 사진 위 버튼, 길찾기 버튼의 모양을 설정합니다.
  private func styleScreen() {
    /// 화면 모드에 따라 달라지는 상세 정보 영역 배경색입니다.
    let paper = UIColor { traits in
      if traits.userInterfaceStyle == .dark {
        return UIColor(red: 0.12, green: 0.13, blue: 0.11, alpha: 1)
      }
      return UIColor(red: 0.98, green: 0.96, blue: 0.91, alpha: 1)
    }
    self.view.backgroundColor = paper
    self.paperView.backgroundColor = paper
    self.paperView.layer.cornerRadius = 25
    self.paperView.layer.maskedCorners = [.layerMinXMinYCorner, .layerMaxXMinYCorner]
    self.scrollView.contentInsetAdjustmentBehavior = .never
    self.mapCallout.layer.cornerRadius = 17
    self.mapCallout.layer.shadowOpacity = 0.2
    self.mapCallout.layer.shadowOffset = CGSize(width: 0, height: 2)
    self.mapCallout.layer.shadowRadius = 3
    self.mapPin.setImage(self.makeMapPin(), for: .normal)
    self.mapPin.contentVerticalAlignment = .bottom
    self.mapPin.layer.shadowOpacity = 0.25
    self.mapPin.layer.shadowOffset = CGSize(width: 0, height: 1)
    self.mapPin.layer.shadowRadius = 1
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

    self.backButton.configuration = self.photoButtonConfiguration(
      symbol: "chevron.left",
      tint: .label
    )
    self.backButton.accessibilityLabel = "뒤로"
    self.placeNameLabel.accessibilityTraits.insert(.header)
    self.placeNameLabel.font = UIFontMetrics(forTextStyle: .title1).scaledFont(
      for: .systemFont(ofSize: 30, weight: .bold)
    )

    /// 아이콘과 제목을 함께 표시할 길찾기 버튼 설정입니다.
    var route = UIButton.Configuration.filled()
    route.title = "길찾기"
    route.image = UIImage(systemName: "arrow.turn.up.right")
    route.imagePadding = 8
    route.cornerStyle = .capsule
    route.baseBackgroundColor = UIColor(red: 0.32, green: 0.45, blue: 0.17, alpha: 1)
    route.baseForegroundColor = .white
    route.contentInsets = NSDirectionalEdgeInsets(top: 13, leading: 18, bottom: 13, trailing: 18)
    self.routeButton.configuration = route
  }

  /// 사진 위에 표시할 원형 버튼의 모양을 구성합니다.
  ///
  /// - Parameters:
  ///   - symbol: 버튼에 사용할 시스템 이미지 이름입니다.
  ///   - tint: 아이콘에 적용할 색상입니다.
  /// - Returns: 아이콘과 배경색을 적용한 버튼 설정입니다.
  private func photoButtonConfiguration(symbol: String, tint: UIColor) -> UIButton.Configuration {
    /// 사진 위에서 아이콘을 구분할 수 있도록 배경을 채운 버튼 설정입니다.
    var configuration = UIButton.Configuration.filled()
    configuration.image = UIImage(systemName: symbol)
    configuration.preferredSymbolConfigurationForImage = UIImage.SymbolConfiguration(
      pointSize: 17,
      weight: .semibold
    )
    configuration.baseBackgroundColor = .systemBackground
    configuration.baseForegroundColor = tint
    configuration.cornerStyle = .capsule
    return configuration
  }

  /// 장소 정보와 접근성 문구를 갱신하고 사진과 지도 조회를 시작합니다.
  private func render() {
    /// 화면에 반영할 상세 상태입니다.
    guard let viewModel = self.viewModel else { return }

    /// 상세 문구와 대표 사진을 표시할 장소입니다.
    let place = viewModel.place
    self.placeNameLabel.text = place.name
    self.ratingLabel.text = viewModel.ratingText
    self.categoryLabel.text = "·  \(place.category)"
    self.summaryLabel.text = viewModel.displayText(place.details?.summary)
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
    self.renderFavorite(isSaved: viewModel.isFavorite)
    self.renderPhoto(for: place)
    self.renderMap(for: viewModel)
  }

  /// 저장 여부에 따라 빨간 하트 모양과 접근성 안내를 갱신합니다.
  ///
  /// - Parameter isSaved: 이미 즐겨찾기에 저장했는지 나타냅니다.
  private func renderFavorite(isSaved: Bool) {
    /// 저장 여부에 해당하는 하트 아이콘 이름입니다.
    let symbol = isSaved ? "heart.fill" : "heart"
    /// 스토리보드의 버튼에 적용할 빨간 하트 이미지입니다.
    let image = UIImage(systemName: symbol)?
      .withTintColor(.systemRed, renderingMode: .alwaysOriginal)
    self.favoriteButton.configuration?.preferredSymbolConfigurationForImage =
      UIImage.SymbolConfiguration(pointSize: 17, weight: .semibold)
    self.favoriteButton.configuration?.image = image
    self.favoriteButton.accessibilityLabel = isSaved ? "즐겨찾기 취소" : "즐겨찾기에 저장"
  }

  /// 기본 이미지를 먼저 표시하고 대표 사진을 받으면 교체합니다.
  ///
  /// - Parameter place: 방문 목적과 대표 사진 주소를 제공하는 장소입니다.
  private func renderPhoto(for place: PlaceDetail) {
    self.photoTask?.cancel()

    /// 사진이 없거나 불러오지 못한 경우 사용할 기본 이미지 이름입니다.
    let assetName = place.purpose?.imageAssetName ?? "PlaceDetailRest"
    self.heroImageView.image = PlacePhoto.bundled(
      category: place.category,
      url: place.details?.imageURL,
      defaultAsset: assetName
    )
    self.heroImageView.accessibilityLabel = "\(place.name) 임시 사진"

    /// 대표 사진을 내려받을 주소입니다.
    guard let url = place.details?.imageURL else { return }
    self.photoTask = Task { [weak self] in
      guard let image = await PlacePhoto.load(url), !Task.isCancelled else { return }
      self?.heroImageView.image = image
      if url.scheme != "routus-sample" {
        self?.heroImageView.accessibilityLabel = "\(place.name) 대표 사진"
      }
    }
  }

  /// 미니 지도에 사용할 파란색 핀을 그립니다.
  ///
  /// - Returns: 원래 색상을 유지하는 핀 이미지입니다.
  private func makeMapPin() -> UIImage {
    /// 가로 26포인트, 세로 39포인트의 핀을 그리는 도구입니다.
    let renderer = UIGraphicsImageRenderer(size: CGSize(width: 26, height: 39))
    return renderer.image { _ in
      /// 둥근 머리와 뾰족한 끝을 잇는 핀의 외곽선입니다.
      let pin = UIBezierPath()
      pin.addArc(
        withCenter: CGPoint(x: 13, y: 13),
        radius: 13,
        startAngle: .pi,
        endAngle: 2 * .pi,
        clockwise: true
      )
      pin.addCurve(
        to: CGPoint(x: 13, y: 39),
        controlPoint1: CGPoint(x: 26, y: 22),
        controlPoint2: CGPoint(x: 17, y: 25)
      )
      pin.addCurve(
        to: CGPoint(x: 0, y: 13),
        controlPoint1: CGPoint(x: 9, y: 25),
        controlPoint2: CGPoint(x: 0, y: 22)
      )
      UIColor(red: 0.16, green: 0.53, blue: 0.98, alpha: 1).setFill()
      pin.fill()
      UIColor.white.setFill()
      UIBezierPath(ovalIn: CGRect(x: 9, y: 9, width: 8, height: 8)).fill()
    }.withRenderingMode(.alwaysOriginal)
  }

  /// 이전 지도 요청을 취소하고 좌표 또는 주소로 미니 지도를 표시합니다.
  ///
  /// - Parameter viewModel: 지도 중심과 핀 이름을 결정하는 장소 정보입니다.
  private func renderMap(for viewModel: PlaceDetailViewModel) {
    self.mapTask?.cancel()
    self.mapPin.isHidden = true
    self.mapCallout.isHidden = true
    self.mapImageView.image = nil
    self.mapImageView.isHidden = true
    self.mapPlaceholder.isHidden = false
    /// 좌표가 없을 때 검색할 주소입니다.
    let address = viewModel.place.details?.address?
      .trimmingCharacters(in: .whitespacesAndNewlines)
    /// 미니 지도와 안내에 공통으로 사용할 정확한 장소 좌표다.
    let coordinate = viewModel.destinationCoordinate
    guard coordinate != nil || address?.isEmpty == false else {
      self.mapMessageLabel.text = "위치 정보 없음"
      return
    }

    self.mapMessageLabel.text = "카카오맵 불러오는 중…"
    /// 지도 이미지를 요청할 서비스입니다.
    let mapService = self.mapService
    /// 핀에 표시할 장소 이름입니다.
    let placeName = viewModel.place.name
    self.mapTask = Task { [weak self] in
      do {
        /// 지도 이미지와 실제로 조회한 중심 좌표입니다.
        let result = try await mapService.mapImage(address: address, coordinate: coordinate)
        try Task.checkCancellation()
        /// 응답 데이터에서 읽은 지도 이미지입니다.
        guard let image = UIImage(data: result.data) else {
          throw KakaoStaticMapService.MapError.invalidResponse
        }
        self?.viewModel?.place.latitude = result.center.latitude
        self?.viewModel?.place.longitude = result.center.longitude
        self?.viewModel?.place.isApproximateLocation = result.isApproximate
        /// 동 중심을 사용한 경우 이를 명시한 지도 설명입니다.
        let caption = result.isApproximate ? "\(placeName) · 동 중심" : placeName
        self?.mapNameLabel.text = "   \(caption)   "
        self?.mapCallout.isHidden = false
        self?.mapPin.isHidden = false
        self?.mapImageView.image = image
        self?.mapImageView.accessibilityLabel = "\(caption) 주변 카카오맵"
        self?.mapImageView.isHidden = false
        self?.mapPlaceholder.isHidden = true
      } catch KakaoStaticMapService.MapError.locationUnavailable {
        guard !Task.isCancelled else { return }
        self?.mapMessageLabel.text = "주소 위치를 찾지 못했어요."
      } catch {
        guard !Task.isCancelled else { return }
        self?.mapMessageLabel.text = "카카오맵을 불러오지 못했어요."
      }
    }
  }

  // MARK: - Actions

  /// 지도 핀을 누르면 장소 말풍선을 표시합니다.
  @IBAction private func showMapCallout() {
    self.mapCallout.isHidden = false
  }

  /// 지도 핀은 유지하고 장소 말풍선만 숨깁니다.
  @IBAction private func hideMapCallout() {
    self.mapCallout.isHidden = true
  }

  /// 지도와 연결된 상세 및 단독 상세의 길찾기 전환을 준비한다.
  ///
  /// - Parameters:
  ///   - segue: 길찾기 화면으로의 전환이다.
  ///   - sender: 공통 진입 정보 또는 단독 실행 시의 출발 좌표다.
  override func prepare(for segue: UIStoryboardSegue, sender: Any?) {
    super.prepare(for: segue, sender: sender)
    guard segue.identifier == self.walkingSegueID,
      let editor = segue.destination as? WalkingDirectionsViewController else { return }
    if let entry = sender as? WalkingRouteEntry {
      self.walkingCoordinator?.configureWalkingDirections(
        editor,
        entry: entry,
        from: self.navigationController
      )
    } else if let origin = sender as? Coordinate, let detail = self.viewModel {
      editor.initialOrigin = origin
      MainMapCoordinator.prepareStandaloneDirections(editor, detail: detail)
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

  /// 저장소에서 상태 전환이 성공하면 하트와 안내를 갱신합니다.
  @IBAction private func saveFavorite() {
    /// 즐겨찾기에 저장할 장소입니다.
    guard let place = self.viewModel?.place else { return }

    /// 호출한 화면에서 전달한 저장 상태 전환 함수입니다.
    guard let onToggleFavorite = self.onToggleFavorite else {
      self.showMessage("지금은 즐겨찾기를 변경할 수 없어요.")
      return
    }
    do {
      /// 상태 전환 후 실제로 저장되어 있는지 나타냅니다.
      let isSaved = try onToggleFavorite(place)
      self.viewModel?.isFavorite = isSaved
      self.renderFavorite(isSaved: isSaved)
      self.favoriteToast.show(saved: isSaved, in: self.view)
    } catch {
      self.showMessage("즐겨찾기를 변경하지 못했어요. 다시 시도해 주세요.")
    }
  }

  /// 하단 버튼과 지도 핀에서 같은 출발지 확인 절차를 거쳐 길찾기를 엽니다.
  @IBAction private func startWalkingRoute() {
    /// 현재 상세 화면에서 선택한 목적지입니다.
    guard let place = self.viewModel?.place else { return }
    /// 메인 지도에서 처리할 길찾기 요청입니다.
    guard let onStartWalkingRoute = self.onStartWalkingRoute else {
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
