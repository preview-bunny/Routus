import MapKit
import UIKit

struct PlaceDetailViewModel {
  let place: PlaceDetail
  var distanceMeters: Int? = nil
  var coordinate: (latitude: Double, longitude: Double)? = nil
  var isFavorite = false

  let missingText = "정보 없음"
  private let locale = Locale(identifier: "ko_KR")

  var ratingText: String {
    let rating = self.place.details?.rating?.formatted(
      .number.precision(.fractionLength(1)).locale(self.locale)
    )
    let reviewCount = self.place.details?.reviewCount?.formatted(.number.locale(self.locale))

    if let rating, let reviewCount {
      return "\(rating) (리뷰 \(reviewCount)개)"
    }
    if let rating {
      return rating
    }
    if let reviewCount {
      return "리뷰 \(reviewCount)개"
    }
    return self.missingText
  }

  var priceText: String {
    guard let price = self.place.details?.priceKRWPerPerson else {
      return "1인 가격 · \(self.missingText)"
    }
    if price == 0 {
      return "1인 무료"
    }
    return "1인 \(price.formatted(.number.locale(self.locale)))원"
  }

  var distanceText: String? {
    guard let distance = self.distanceMeters else { return nil }

    if distance < 1_000 {
      return "직선거리 \(distance.formatted(.number.locale(self.locale)))m"
    }
    let kilometers = (Double(distance) / 1_000).formatted(
      .number.precision(.fractionLength(0...1)).locale(self.locale)
    )
    return "직선거리 \(kilometers)km"
  }

  func displayText(_ text: String?) -> String {
    guard let text, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
      return self.missingText
    }
    return text
  }
}

final class PlaceDetailViewController: UIViewController {
  @IBOutlet private weak var scrollView: UIScrollView!
  @IBOutlet private weak var heroImageView: UIImageView!
  @IBOutlet private weak var heroFadeView: UIView!
  @IBOutlet private weak var paperView: UIView!
  @IBOutlet private weak var backButton: UIButton!
  @IBOutlet private weak var favoriteButton: UIButton!
  @IBOutlet private weak var routeButton: UIButton!
  @IBOutlet private weak var placeNameLabel: UILabel!
  @IBOutlet private weak var ratingLabel: UILabel!
  @IBOutlet private weak var categoryLabel: UILabel!
  @IBOutlet private weak var summaryLabel: UILabel!
  @IBOutlet private weak var addressLabel: UILabel!
  @IBOutlet private weak var openingHoursLabel: UILabel!
  @IBOutlet private weak var priceLabel: UILabel!
  @IBOutlet private weak var distanceRow: UIStackView!
  @IBOutlet private weak var distanceLabel: UILabel!
  @IBOutlet private weak var mapContainer: UIView!
  @IBOutlet private weak var mapPlaceholder: UIStackView!

  private var viewModel: PlaceDetailViewModel?
  private var onSaveFavorite: ((PlaceDetail) throws -> Void)?
  private var onStartWalkingRoute: ((PlaceDetail) -> Void)?
  private var photoTask: Task<Void, Never>?
  private var miniMap: MKMapView?
  private var wasNavigationBarHidden: Bool?
  private let heroFade = CAGradientLayer()

  override var preferredStatusBarStyle: UIStatusBarStyle { .lightContent }

  override func awakeFromNib() {
    super.awakeFromNib()
    self.hidesBottomBarWhenPushed = true
  }

  override func viewDidLoad() {
    super.viewDidLoad()
    self.styleScreen()
    if self.viewModel == nil, let sample = samplePlaces.first {
      self.viewModel = PlaceDetailViewModel(place: sample)
    }
    self.render()
  }

  override func viewWillAppear(_ animated: Bool) {
    super.viewWillAppear(animated)
    if let navigationController = self.navigationController {
      self.wasNavigationBarHidden = navigationController.isNavigationBarHidden
      navigationController.setNavigationBarHidden(true, animated: animated)
    }
    self.backButton.isUserInteractionEnabled = self.canGoBack
    self.backButton.accessibilityElementsHidden = !self.canGoBack
    self.backButton.alpha = self.canGoBack ? 1 : 0.65
  }

  override func viewWillDisappear(_ animated: Bool) {
    super.viewWillDisappear(animated)
    if let wasNavigationBarHidden = self.wasNavigationBarHidden {
      self.navigationController?.setNavigationBarHidden(wasNavigationBarHidden, animated: animated)
    }
  }

  override func viewDidLayoutSubviews() {
    super.viewDidLayoutSubviews()
    self.heroFade.frame = self.heroFadeView.bounds
  }

  /// 지도나 즐겨찾기에서 선택한 장소와 화면 동작을 전달합니다.
  func configure(
    with viewModel: PlaceDetailViewModel,
    onSaveFavorite: ((PlaceDetail) throws -> Void)? = nil,
    onStartWalkingRoute: ((PlaceDetail) -> Void)? = nil
  ) {
    self.viewModel = viewModel
    self.onSaveFavorite = onSaveFavorite
    self.onStartWalkingRoute = onStartWalkingRoute
    if self.isViewLoaded {
      self.render()
    }
  }

  // MARK: - Appearance

  private func styleScreen() {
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

  private func photoButtonConfiguration(symbol: String, tint: UIColor) -> UIButton.Configuration {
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

  private func render() {
    guard let viewModel = self.viewModel else { return }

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
    let openingHours = self.openingHoursLabel.text ?? ""
    self.openingHoursLabel.accessibilityLabel = "영업시간, \(openingHours)"
    self.ratingLabel.accessibilityLabel = "평점, \(viewModel.ratingText)"
    self.renderFavorite(isSaved: viewModel.isFavorite)
    self.renderPhoto(for: place)
    self.renderMap(for: viewModel)
  }

  private func renderFavorite(isSaved: Bool) {
    self.favoriteButton.configuration = self.photoButtonConfiguration(
      symbol: isSaved ? "heart.fill" : "heart",
      tint: .systemRed
    )
    let label = isSaved ? "즐겨찾기 저장됨" : "즐겨찾기에 저장"
    self.favoriteButton.accessibilityLabel = label
    self.favoriteButton.isUserInteractionEnabled = !isSaved
    if isSaved {
      self.favoriteButton.accessibilityTraits.insert(.notEnabled)
    } else {
      self.favoriteButton.accessibilityTraits.remove(.notEnabled)
    }
  }

  private func renderPhoto(for place: PlaceDetail) {
    self.photoTask?.cancel()
    let assetName = place.purpose?.imageAssetName ?? "PlaceDetailRest"
    self.heroImageView.image = UIImage(named: assetName)
    self.heroImageView.accessibilityLabel = "\(place.name) 대표 사진"

    guard let url = place.details?.imageURL else { return }
    self.photoTask = Task { [weak self] in
      guard let (data, response) = try? await URLSession.shared.data(from: url),
        let httpResponse = response as? HTTPURLResponse,
        (200..<300).contains(httpResponse.statusCode),
        !Task.isCancelled,
        let image = UIImage(data: data) else {
        return
      }
      self?.heroImageView.image = image
    }
  }

  private func renderMap(for viewModel: PlaceDetailViewModel) {
    self.miniMap?.removeFromSuperview()
    self.miniMap = nil
    self.mapPlaceholder.isHidden = false
    guard let location = viewModel.coordinate else { return }
    let coordinate = CLLocationCoordinate2D(
      latitude: location.latitude,
      longitude: location.longitude
    )
    guard CLLocationCoordinate2DIsValid(coordinate) else { return }

    let map = MKMapView()
    map.translatesAutoresizingMaskIntoConstraints = false
    map.isUserInteractionEnabled = false
    map.pointOfInterestFilter = .excludingAll
    map.showsCompass = false
    map.accessibilityLabel = "\(viewModel.place.name) 위치 지도"

    let marker = MKPointAnnotation()
    marker.coordinate = coordinate
    marker.title = viewModel.place.name
    map.addAnnotation(marker)
    map.setRegion(
      MKCoordinateRegion(center: coordinate, latitudinalMeters: 430, longitudinalMeters: 430),
      animated: false
    )

    self.mapContainer.addSubview(map)
    NSLayoutConstraint.activate([
      map.topAnchor.constraint(equalTo: self.mapContainer.topAnchor),
      map.leadingAnchor.constraint(equalTo: self.mapContainer.leadingAnchor),
      map.trailingAnchor.constraint(equalTo: self.mapContainer.trailingAnchor),
      map.bottomAnchor.constraint(equalTo: self.mapContainer.bottomAnchor),
    ])
    self.miniMap = map
    self.mapPlaceholder.isHidden = true
  }

  // MARK: - Actions

  private var canGoBack: Bool {
    if let navigationController = self.navigationController,
      navigationController.viewControllers.first !== self {
      return true
    }
    return self.presentingViewController != nil
  }

  @IBAction private func goBack() {
    if let navigationController = self.navigationController,
      navigationController.viewControllers.first !== self {
      navigationController.popViewController(animated: true)
    } else if self.presentingViewController != nil {
      self.dismiss(animated: true)
    }
  }

  @IBAction private func saveFavorite() {
    guard let place = self.viewModel?.place else { return }
    guard let onSaveFavorite = self.onSaveFavorite else {
      self.showMessage("지금은 즐겨찾기에 저장할 수 없어요.")
      return
    }
    do {
      try onSaveFavorite(place)
      self.viewModel?.isFavorite = true
      self.renderFavorite(isSaved: true)
    } catch {
      self.showMessage("즐겨찾기에 저장하지 못했어요. 다시 시도해 주세요.")
    }
  }

  @IBAction private func startWalkingRoute() {
    guard let place = self.viewModel?.place else { return }
    guard let onStartWalkingRoute = self.onStartWalkingRoute else {
      self.showMessage("지금은 도보 길찾기를 이용할 수 없어요.")
      return
    }
    onStartWalkingRoute(place)
  }

  private func showMessage(_ message: String) {
    let alert = UIAlertController(title: message, message: nil, preferredStyle: .alert)
    alert.addAction(UIAlertAction(title: "확인", style: .default))
    self.present(alert, animated: true)
  }
}
