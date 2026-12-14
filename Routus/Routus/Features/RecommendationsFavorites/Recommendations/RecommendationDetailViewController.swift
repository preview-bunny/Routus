// xcode: set sdk=iOS

import MapKit
import UIKit

final class RecommendationDetailViewController: UIViewController {
  @IBOutlet private weak var photoView: UIImageView!
  @IBOutlet private weak var activityLabel: UILabel!
  @IBOutlet private weak var placeLabel: UILabel!
  @IBOutlet private weak var reasonCard: UIView!
  @IBOutlet private weak var reasonTitleLabel: UILabel!
  @IBOutlet private weak var reasonLabel: UILabel!
  @IBOutlet private weak var durationLabel: UILabel!
  @IBOutlet private weak var costLabel: UILabel!
  @IBOutlet private weak var favoriteButton: UIButton!
  @IBOutlet private weak var walkingButton: UIButton!
  @IBOutlet private weak var mapView: MKMapView!

  var viewModel: RecommendationDetailViewModel?
  var onStartWalkingRoute: ((Place) -> Void)?
  private var photoTask: Task<Void, Never>?

  override func viewDidLoad() {
    super.viewDidLoad()
    self.navigationItem.title = "추천 상세"
    self.navigationItem.largeTitleDisplayMode = .never
    guard let viewModel = self.viewModel else { return }
    self.activityLabel.text = viewModel.title
    self.placeLabel.text = "\(viewModel.place.name) · \(viewModel.place.category)"
    self.reasonCard.isHidden = viewModel.reason?.isEmpty ?? true
    self.reasonLabel.text = viewModel.reason
    if viewModel.place.recommendation == nil {
      self.reasonTitleLabel.text = "장소 소개"
    }
    self.durationLabel.text = viewModel.duration
    self.durationLabel.isHidden = viewModel.duration == nil
    self.costLabel.text = viewModel.cost
    self.costLabel.isHidden = viewModel.cost == nil
    self.walkingButton.isEnabled = self.onStartWalkingRoute != nil
    self.refreshFavorite()
    self.showLocation(viewModel.place)
    self.loadPhoto(viewModel.place.details?.imageURL)
  }

  override func viewDidDisappear(_ animated: Bool) {
    super.viewDidDisappear(animated)
    if self.isMovingFromParent || self.isBeingDismissed {
      self.photoTask?.cancel()
    }
  }

  @IBAction private func favoriteButtonDidTap(_ sender: UIButton) {
    guard let viewModel = self.viewModel else { return }
    do {
      try viewModel.save()
      self.refreshFavorite()
    } catch {
      self.showRoutusMessage("즐겨찾기에 저장하지 못했어요")
    }
  }

  @IBAction private func walkingButtonDidTap(_ sender: UIButton) {
    guard let place = self.viewModel?.place else { return }
    self.onStartWalkingRoute?(place)
  }

  private func refreshFavorite() {
    let isSaved = (try? self.viewModel?.isSaved()) ?? false
    let symbol = isSaved ? "heart.fill" : "heart"
    self.favoriteButton.setImage(UIImage(systemName: symbol), for: .normal)
    self.favoriteButton.accessibilityLabel = isSaved ? "즐겨찾기에 저장됨" : "즐겨찾기에 저장"
  }

  private func showLocation(_ place: Place) {
    let coordinate = CLLocationCoordinate2D(
      latitude: place.coordinate.latitude,
      longitude: place.coordinate.longitude
    )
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

  private func loadPhoto(_ url: URL?) {
    self.photoView.image = PlacePhoto.placeholder
    guard let url else {
      self.photoView.isHidden = true
      return
    }
    self.photoTask = Task { [weak self] in
      guard let image = await PlacePhoto.load(url), !Task.isCancelled else { return }
      self?.photoView.image = image
    }
  }
}

extension UIViewController {
  func showRoutusMessage(_ title: String, message: String? = nil) {
    let alert = UIAlertController(title: title, message: message, preferredStyle: .alert)
    alert.addAction(UIAlertAction(title: "확인", style: .default))
    self.present(alert, animated: true)
  }
}
