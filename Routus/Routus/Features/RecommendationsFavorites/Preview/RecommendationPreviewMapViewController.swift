import MapKit
import UIKit

/// 미리보기 지도에서 장소 마커와 추천 진입점을 표시한다.
final class RecommendationPreviewMapViewController: UIViewController {
  /// 추천 결과 마커를 표시할 지도다.
  @IBOutlet private weak var mapView: MKMapView!

  /// 추천 카드를 눌렀을 때 조건 입력을 요청한다.
  var onRequestRecommendation: (() -> Void)?
  /// 지도 빈 곳을 눌렀을 때 결과 시트 전환을 요청한다.
  var onMapTap: (() -> Void)?

  /// 초기 지도 범위와 탭 제스처를 설정한다.
  override func viewDidLoad() {
    super.viewDidLoad()
    /// 지도 빈 곳의 탭을 감지하는 제스처다.
    let tap = UITapGestureRecognizer(target: self, action: #selector(self.mapDidTap))
    tap.cancelsTouchesInView = false
    tap.delegate = self
    self.mapView.addGestureRecognizer(tap)
    self.navigationItem.title = "지도"
    self.mapView.pointOfInterestFilter = .excludingAll
    /// 최초에 표시할 샘플 지역의 중심이다.
    let center = SamplePlaceSearchService.center
    self.mapView.setRegion(
      MKCoordinateRegion(
        center: CLLocationCoordinate2D(latitude: center.latitude, longitude: center.longitude),
        latitudinalMeters: 1_800,
        longitudinalMeters: 1_800
      ),
      animated: false
    )
  }

  /// 추천 카드 탭을 화면 전환 담당자에게 전달한다.
  ///
  /// - Parameter sender: 사용자 입력이 발생한 컨트롤.
  @IBAction private func recommendationButtonDidTap(_ sender: UIButton) {
    self.onRequestRecommendation?()
  }

  /// 이전 마커를 새 검색 결과의 마커로 교체한다.
  ///
  /// - Parameter places: 검색 결과로 표시할 장소 목록.
  func show(_ places: [Place]) {
    self.loadViewIfNeeded()
    self.mapView.removeAnnotations(self.mapView.annotations)
    /// 이번 검색 결과에 해당하는 지도 마커들이다.
    let pins = places.map { place in
      /// 장소의 좌표와 이름을 담은 마커다.
      let annotation = MKPointAnnotation()
      annotation.coordinate = CLLocationCoordinate2D(
        latitude: place.coordinate.latitude,
        longitude: place.coordinate.longitude
      )
      annotation.title = place.name
      return annotation
    }
    self.mapView.addAnnotations(pins)
  }
}

/// 지도 컨트롤과 마커를 일반 지도 탭에서 제외한다.
extension RecommendationPreviewMapViewController: UIGestureRecognizerDelegate {
  /// 지도 탭을 결과 시트 전환 동작에 전달한다.
  @objc private func mapDidTap() {
    self.onMapTap?()
  }

  /// 터치한 뷰가 일반 지도 탭의 대상인지 판별한다.
  ///
  /// - Parameters:
  ///   - gestureRecognizer: 지도 탭을 처리하는 제스처 인식기.
  ///   - touch: 지도가 수신한 터치.
  /// - Returns: 지도 컨트롤이나 마커 밖의 터치면 참.
  func gestureRecognizer(
    _ gestureRecognizer: UIGestureRecognizer,
    shouldReceive touch: UITouch
  ) -> Bool {
    /// 컨트롤이나 마커에 속하는지 확인할 뷰다.
    var view = touch.view
    while let current = view {
      if current is MKAnnotationView || current is UIControl { return false }
      view = current.superview
    }
    return true
  }
}
