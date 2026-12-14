import MapKit
import UIKit

final class RecommendationPreviewMapViewController: UIViewController {
  @IBOutlet private weak var mapView: MKMapView!

  var onRequestRecommendation: (() -> Void)?
  var onMapTap: (() -> Void)?

  override func viewDidLoad() {
    super.viewDidLoad()
    let tap = UITapGestureRecognizer(target: self, action: #selector(self.mapDidTap))
    tap.cancelsTouchesInView = false
    tap.delegate = self
    self.mapView.addGestureRecognizer(tap)
    self.navigationItem.title = "지도"
    self.mapView.pointOfInterestFilter = .excludingAll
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

  @IBAction private func recommendationButtonDidTap(_ sender: UIButton) {
    self.onRequestRecommendation?()
  }

  func show(_ places: [Place]) {
    self.loadViewIfNeeded()
    self.mapView.removeAnnotations(self.mapView.annotations)
    let pins = places.map { place in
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

extension RecommendationPreviewMapViewController: UIGestureRecognizerDelegate {
  @objc private func mapDidTap() {
    self.onMapTap?()
  }

  func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch)
    -> Bool {
    var view = touch.view
    while let current = view {
      if current is MKAnnotationView || current is UIControl { return false }
      view = current.superview
    }
    return true
  }
}
