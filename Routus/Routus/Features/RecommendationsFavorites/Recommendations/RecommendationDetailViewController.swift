// xcode: set sdk=iOS

import MapKit
import UIKit

/// 선택한 장소의 상세 정보와 추천 코멘트 및 도보 경로를 표시한다.
final class RecommendationDetailViewController: UIViewController {
  /// 상세를 닫으면 함께 취소할 출발지 확인 작업이다.
  let originRequest = WalkingOriginRequest()
  /// 현재 탭에서 길찾기 진입과 안내 시작을 준비하는 객체다.
  weak var walkingCoordinator: MainMapCoordinator?
  /// 지도와 공유하는 위치 서비스다.
  var originService: LocationService?

  /// 장소의 대표 사진을 표시한다.
  @IBOutlet private weak var photoView: UIImageView!
  /// 추천 코멘트에 포함된 활동 이름을 표시한다.
  @IBOutlet private weak var activityLabel: UILabel!
  /// 추천한 장소의 이름을 상세 제목으로 표시한다.
  @IBOutlet private weak var placeLabel: UILabel!
  /// 장소의 평점과 리뷰 수를 표시한다.
  @IBOutlet private weak var ratingLabel: UILabel!
  /// 장소 분류 이름을 표시한다.
  @IBOutlet private weak var categoryLabel: UILabel!
  /// 장소 분류를 감싸는 배경이다.
  @IBOutlet private weak var categoryPill: UIView!
  /// 서버에서 받은 장소 소개를 표시한다.
  @IBOutlet private weak var summaryLabel: UILabel!
  /// 장소의 주소를 표시한다.
  @IBOutlet private weak var addressLabel: UILabel!
  /// 장소의 영업시간을 표시한다.
  @IBOutlet private weak var openingHoursLabel: UILabel!
  /// 장소의 1인 가격을 표시한다.
  @IBOutlet private weak var priceLabel: UILabel!
  /// 검색 기준점에서 장소까지의 직선거리를 표시한다.
  @IBOutlet private weak var distanceLabel: UILabel!
  /// 직선거리가 제공될 때 표시하는 방문 정보 행이다.
  @IBOutlet private weak var distanceRow: UIStackView!
  /// 추천 이유를 담는 카드다.
  @IBOutlet private weak var reasonCard: UIView!
  /// 추천 코멘트 카드의 제목을 표시한다.
  @IBOutlet private weak var reasonTitleLabel: UILabel!
  /// 추천 활동을 제안한 이유를 표시한다.
  @IBOutlet private weak var reasonLabel: UILabel!
  /// 예상 소요 시간을 표시한다.
  @IBOutlet private weak var durationLabel: UILabel!
  /// 예상 1인 비용을 표시한다.
  @IBOutlet private weak var costLabel: UILabel!
  /// 시간을 제공할 때 표시하는 행이다.
  @IBOutlet private weak var durationRow: UIStackView!
  /// 비용을 제공할 때 표시하는 행이다.
  @IBOutlet private weak var costRow: UIStackView!
  /// 이전 화면으로 돌아가는 버튼이다.
  @IBOutlet private weak var backButton: UIButton!
  /// 즐겨찾기 저장 상태를 전환하는 버튼이다.
  @IBOutlet private weak var favoriteButton: UIButton!
  /// 도보 길찾기 시작을 요청하는 버튼이다.
  @IBOutlet private weak var walkingButton: UIButton!
  /// 장소와 경로 미리보기를 표시하는 지도다.
  @IBOutlet private weak var mapView: MKMapView!
  /// 샘플 경로와 조회된 도보 경로를 구분해 안내한다.
  @IBOutlet private weak var routeCaption: UILabel!

  /// 추천 상세에 표시할 장소와 저장 상태를 제공한다.
  var viewModel: RecommendationDetailViewModel?
  /// 독립 미리보기에서 길찾기 대신 기존 안내를 표시한다.
  var onPreviewWalkingRoute: ((Place) -> Void)?
  /// 미리보기 경로의 출발 좌표다.
  var previewRouteOrigin: Coordinate?
  /// 대표 사진을 불러오는 작업이다.
  private var photoTask: Task<Void, Never>?
  /// 도보 경로 응답을 기다리는 작업이다.
  private var routeTask: Task<Void, Never>?
  /// 화면을 떠날 때 취소할 경로 조회 객체다.
  private var directions: MKDirections?
  /// 지도에 표시 중인 경로선이다.
  private var routePolyline: MKPolyline?
  /// 실제 도보 경로를 받기 전에 샘플 선을 표시하는지 나타낸다.
  private var isSampleRoute = false

  /// 즐겨찾기 변경 결과를 표시하는 안내다.
  private let favoriteToast = FavoriteToast()

  /// 추천 상세 정보를 표시하고 사진과 경로를 불러온다.
  override func viewDidLoad() {
    super.viewDidLoad()
    self.configureAppearance()
    guard let viewModel = self.viewModel else { return }
    self.renderPlaceInformation(viewModel.place)
    self.activityLabel.text = viewModel.title
    self.activityLabel.isHidden = viewModel.place.name == viewModel.title
    self.reasonCard.isHidden = viewModel.reason.isEmpty
    self.reasonLabel.text = viewModel.reason
    if viewModel.showsExample {
      self.reasonTitleLabel.text = "추천 예시"
    }
    self.durationLabel.text = viewModel.duration
    self.durationRow.isHidden = viewModel.duration == nil
    self.costLabel.text = viewModel.cost
    self.costRow.isHidden = viewModel.cost == nil
    self.walkingButton.isEnabled =
      self.walkingCoordinator != nil || self.onPreviewWalkingRoute != nil
    self.refreshFavorite(isSaved: (try? viewModel.isSaved()) ?? false)
    self.showLocation(viewModel.place)
    if let origin = self.previewRouteOrigin {
      self.loadPreviewRoute(from: origin, to: viewModel.place.coordinate)
    }
    self.loadPhoto(for: viewModel.place)
  }

  /// 공통 장소 상세의 형식으로 서버에서 받은 장소 정보를 표시한다.
  ///
  /// - Parameter place: 추천 검색 응답에서 선택한 장소다.
  private func renderPlaceInformation(_ place: Place) {
    /// 공통 장소 상세의 평점·가격·거리 표시 형식을 제공한다.
    let details = PlaceDetailViewModel(
      place: PlaceDetail(place),
      distanceMeters: place.distanceMeters
    )
    self.placeLabel.text = place.name
    self.categoryLabel.text = place.category
    self.categoryPill.isHidden = place.category.isEmpty
    self.ratingLabel.text = details.ratingText
    self.summaryLabel.text = details.displayText(place.details?.summary)
    self.addressLabel.text = details.displayText(place.details?.address)
    self.openingHoursLabel.text = details.displayText(place.details?.openingHoursText)
    self.priceLabel.text = details.priceText
    self.distanceLabel.text = details.distanceText
    self.distanceRow.isHidden = details.distanceText == nil
    self.ratingLabel.accessibilityLabel = "평점, \(details.ratingText)"
    self.addressLabel.accessibilityLabel = "주소, \(self.addressLabel.text ?? "")"
    self.openingHoursLabel.accessibilityLabel =
      "영업시간, \(self.openingHoursLabel.text ?? "")"
  }

  /// 상세 화면의 자체 뒤로 가기 버튼을 사용하도록 내비게이션 바를 숨긴다.
  ///
  /// - Parameter animated: 화면 전환에 애니메이션을 적용할지 여부.
  override func viewWillAppear(_ animated: Bool) {
    super.viewWillAppear(animated)
    self.navigationController?.setNavigationBarHidden(true, animated: animated)
  }

  /// 상세에서 돌아갈 때 출발지 확인을 취소하고 내비게이션 바를 복원한다.
  ///
  /// - Parameter animated: 화면 전환에 애니메이션을 적용할지 여부.
  override func viewWillDisappear(_ animated: Bool) {
    super.viewWillDisappear(animated)
    self.cancelWalkingOrigin()
    if self.navigationController?.topViewController !== self {
      self.navigationController?.setNavigationBarHidden(false, animated: animated)
    }
  }

  /// 상세가 닫히면 진행 중인 사진과 경로 요청을 취소한다.
  ///
  /// - Parameter animated: 화면 전환에 애니메이션을 적용할지 여부.
  override func viewDidDisappear(_ animated: Bool) {
    super.viewDidDisappear(animated)
    if self.isMovingFromParent || self.isBeingDismissed {
      self.photoTask?.cancel()
      self.routeTask?.cancel()
      self.directions?.cancel()
    }
  }

  /// 현재 표시 방식에 맞춰 상세를 닫는다.
  ///
  /// - Parameter sender: 사용자 입력이 발생한 컨트롤.
  @IBAction private func backButtonDidTap(_ sender: UIButton) {
    if
      let navigationController = self.navigationController,
      navigationController.viewControllers.first !== self
    {
      navigationController.popViewController(animated: true)
    } else {
      self.dismiss(animated: true)
    }
  }

  /// 즐겨찾기 저장 상태를 전환하고 하트를 갱신한다.
  ///
  /// - Parameter sender: 사용자 입력이 발생한 컨트롤.
  @IBAction private func favoriteButtonDidTap(_ sender: UIButton) {
    guard let viewModel = self.viewModel else { return }
    do {
      /// 저장소에서 반환한 변경 후 저장 상태다.
      let isSaved = try viewModel.toggleFavorite()
      self.refreshFavorite(isSaved: isSaved)
      self.favoriteToast.show(saved: isSaved, in: self.view)
    } catch {
      self.showRoutusMessage("즐겨찾기를 변경하지 못했어요")
    }
  }

  /// 독립 미리보기는 그대로 유지하고 실제 길찾기는 출발지를 확인한 뒤 연다.
  @IBAction private func requestWalkingDirections() {
    guard let place = self.viewModel?.place else { return }
    if let preview = self.onPreviewWalkingRoute {
      preview(place)
      return
    }
    self.walkingCoordinator?.startWalkingRoute(to: place)
  }

  /// 추천 상세에서 확인한 출발지와 목적지를 공통 길찾기 화면에 전달한다.
  ///
  /// - Parameters:
  ///   - segue: 길찾기 화면으로의 전환이다.
  ///   - sender: 위치 확인을 마친 공통 진입 정보다.
  override func prepare(for segue: UIStoryboardSegue, sender: Any?) {
    super.prepare(for: segue, sender: sender)
    guard segue.identifier == self.walkingSegueID,
      let editor = segue.destination as? WalkingDirectionsViewController,
      let entry = sender as? WalkingRouteEntry else { return }
    self.walkingCoordinator?.configureWalkingDirections(
      editor,
      entry: entry,
      from: self.navigationController
    )
  }

  /// 저장 여부에 따라 하트 이미지와 접근성 이름을 갱신한다.
  ///
  /// - Parameter isSaved: 현재 장소가 즐겨찾기에 저장되어 있으면 참.
  private func refreshFavorite(isSaved: Bool) {
    /// 저장 상태를 표현할 하트 이미지 이름이다.
    let symbol = isSaved ? "heart.fill" : "heart"
    self.favoriteButton.configuration?.image = UIImage(systemName: symbol)?
      .withTintColor(.systemRed, renderingMode: .alwaysOriginal)
    self.favoriteButton.accessibilityLabel = isSaved ? "즐겨찾기 취소" : "즐겨찾기에 저장"
  }

  /// 카드와 미니맵 및 버튼의 모양을 설정한다.
  private func configureAppearance() {
    self.reasonCard.layer.cornerRadius = 12
    self.categoryPill.layer.cornerRadius = 9
    self.mapView.layer.cornerRadius = 12
    self.mapView.pointOfInterestFilter = .excludingAll

    /// 뒤로 가기 버튼의 글래스 스타일 설정이다.
    var back = UIButton.Configuration.glass()
    back.image = UIImage(systemName: "chevron.left")
    back.cornerStyle = .capsule
    self.backButton.configuration = back
    /// 즐겨찾기 버튼의 글래스 스타일 설정이다.
    var favorite = UIButton.Configuration.glass()
    favorite.baseForegroundColor = .systemRed
    favorite.cornerStyle = .capsule
    self.favoriteButton.configuration = favorite
    /// 길찾기 버튼의 강조 스타일 설정이다.
    var walk = UIButton.Configuration.prominentGlass()
    walk.title = "길찾기"
    walk.image = UIImage(systemName: "arrow.turn.up.right")
    walk.imagePadding = 8
    walk.cornerStyle = .capsule
    walk.baseBackgroundColor = .routusAccent
    self.walkingButton.configuration = walk
    self.backButton.accessibilityLabel = "뒤로"
  }

  /// 샘플 경로를 먼저 표시하고 도보 경로를 조회한다.
  ///
  /// 조회에 성공하면 샘플 선을 실제 경로로 교체한다.
  ///
  /// - Parameters:
  ///   - origin: 경로의 출발 좌표.
  ///   - destination: 경로의 도착 좌표.
  private func loadPreviewRoute(from origin: Coordinate, to destination: Coordinate) {
    /// 경로의 출발 위치다.
    let start = CLLocation(latitude: origin.latitude, longitude: origin.longitude)
    /// 경로의 도착 위치다.
    let end = CLLocation(latitude: destination.latitude, longitude: destination.longitude)
    /// 미리보기 선을 그리기 위한 출발점과 중간점 및 도착점이다.
    let samplePoints = [
      start.coordinate,
      CLLocationCoordinate2D(
        latitude: origin.latitude,
        longitude: origin.longitude + (destination.longitude - origin.longitude) * 0.45
      ),
      CLLocationCoordinate2D(
        latitude: destination.latitude,
        longitude: origin.longitude + (destination.longitude - origin.longitude) * 0.45
      ),
      end.coordinate
    ]
    self.showRoute(MKPolyline(coordinates: samplePoints, count: samplePoints.count), sample: true)

    /// 두 위치 사이의 도보 경로 요청이다.
    let request = MKDirections.Request()
    request.source = MKMapItem(location: start, address: nil)
    request.destination = MKMapItem(location: end, address: nil)
    request.transportType = .walking
    /// 지도 서비스에 경로 계산을 요청하는 객체다.
    let directions = MKDirections(request: request)
    self.directions = directions
    self.routeTask = Task { [weak self] in
      guard let response = try? await directions.calculate(),
            let route = response.routes.first, !Task.isCancelled else { return }
      self?.showRoute(route.polyline, sample: false)
    }
  }

  /// 이전 경로를 새 경로선으로 교체하고 표시 범위를 맞춘다.
  ///
  /// - Parameters:
  ///   - polyline: 지도에 표시할 경로선.
  ///   - sample: 실제 조회 결과를 대신하는 샘플 경로인지 여부.
  private func showRoute(_ polyline: MKPolyline, sample: Bool) {
    if let previous = self.routePolyline {
      self.mapView.removeOverlay(previous)
    }
    self.routePolyline = polyline
    self.isSampleRoute = sample
    self.mapView.addOverlay(polyline)
    self.mapView.setVisibleMapRect(
      polyline.boundingMapRect,
      edgePadding: UIEdgeInsets(top: 16, left: 30, bottom: 18, right: 30),
      animated: false
    )
    self.routeCaption.text = sample ? "샘플 경로 미리보기" : "도보 경로 미리보기"
    self.routeCaption.isHidden = false
  }

  /// 장소의 위치에 핀을 추가하고 지도의 중심을 맞춘다.
  ///
  /// - Parameter place: 화면에 표시하거나 저장할 장소.
  private func showLocation(_ place: Place) {
    /// 지도에 표시할 장소의 위도와 경도다.
    let coordinate = CLLocationCoordinate2D(
      latitude: place.coordinate.latitude,
      longitude: place.coordinate.longitude
    )
    /// 장소 이름과 좌표를 담은 목적지 핀이다.
    let pin = MKPointAnnotation()
    pin.coordinate = coordinate
    pin.title = place.name
    self.mapView.addAnnotation(pin)
    self.mapView.setRegion(
      MKCoordinateRegion(center: coordinate, latitudinalMeters: 550, longitudinalMeters: 550),
      animated: false
    )
    self.mapView.accessibilityLabel = "\(place.name) 위치"
  }

  /// 임시 사진을 먼저 표시하고 대표 사진을 받으면 교체한다.
  ///
  /// - Parameter place: 사진을 표시할 장소다.
  private func loadPhoto(for place: Place) {
    self.photoView.image = PlacePhoto.bundled(
      category: place.category,
      url: place.details?.imageURL
    )
    guard let url = place.details?.imageURL else { return }
    self.photoTask = Task { [weak self] in
      guard let image = await PlacePhoto.load(url), !Task.isCancelled else { return }
      self?.photoView.image = image
    }
  }
}

// MARK: - MKMapViewDelegate

/// 미니맵의 경로와 목적지 마커를 그린다.
extension RecommendationDetailViewController: MKMapViewDelegate {
  /// 실제 도보 경로와 샘플 경로의 선 모양을 구분한다.
  ///
  /// - Parameters:
  ///   - mapView: 경로 또는 마커를 그릴 지도.
  ///   - overlay: 렌더링을 요청한 지도 오버레이.
  /// - Returns: 경로선 또는 일반 오버레이 렌더러.
  func mapView(_ mapView: MKMapView, rendererFor overlay: any MKOverlay) -> MKOverlayRenderer {
    guard let route = overlay as? MKPolyline else {
      return MKOverlayRenderer(overlay: overlay)
    }
    /// 경로선의 색과 굵기를 설정할 렌더러다.
    let renderer = MKPolylineRenderer(polyline: route)
    renderer.strokeColor = .routusRoute
    renderer.lineWidth = 3
    renderer.lineCap = .round
    if self.isSampleRoute {
      renderer.lineDashPattern = [6, 5]
    }
    return renderer
  }

  /// 목적지 마커에 사용할 스타일을 구성한다.
  ///
  /// - Parameters:
  ///   - mapView: 경로 또는 마커를 그릴 지도.
  ///   - annotation: 표시할 목적지 주석.
  /// - Returns: 목적지의 위치를 표시할 마커 뷰.
  func mapView(_ mapView: MKMapView, viewFor annotation: any MKAnnotation) -> MKAnnotationView? {
    /// 목적지 마커의 재사용 식별자다.
    let reuseID = "RecommendationPin"
    /// 목적지 핀을 표시할 마커 뷰다.
    let marker = mapView.dequeueReusableAnnotationView(withIdentifier: reuseID)
      as? MKMarkerAnnotationView ?? MKMarkerAnnotationView(
        annotation: annotation,
        reuseIdentifier: reuseID
      )
    marker.annotation = annotation
    marker.markerTintColor = .routusDestination
    marker.glyphImage = UIImage(systemName: "mappin")
    marker.titleVisibility = .hidden
    return marker
  }
}

/// 기능 화면에서 사용하는 안내 창을 제공한다.
extension UIViewController {
  /// 확인 버튼이 있는 안내 창을 표시한다.
  ///
  /// - Parameters:
  ///   - title: 화면에 표시할 제목.
  ///   - message: 제목과 함께 표시할 선택적 설명.
  func showRoutusMessage(_ title: String, message: String? = nil) {
    /// 사용자가 확인하고 닫을 안내 창이다.
    let alert = UIAlertController(title: title, message: message, preferredStyle: .alert)
    alert.addAction(UIAlertAction(title: "확인", style: .default))
    self.present(alert, animated: true)
  }
}

/// 길찾기 버튼에 출발지 확인 상태를 표시한다.
extension RecommendationDetailViewController: WalkingOriginPresenting {
  /// 출발지 확인 후 실행할 스토리보드 전환 식별자다.
  var walkingSegueID: String {
    return "ShowRecommendationWalkingDirections"
  }

  /// 현재 위치 확인 중 진행 표시를 붙일 버튼이다.
  var originButton: UIButton {
    return self.walkingButton
  }
}
