// xcode: set sdk=iOS

import MapKit
import UIKit

final class RecommendationDetailViewController: UIViewController {
  @IBOutlet private weak var photoView: UIImageView!
  @IBOutlet private weak var heroHeight: NSLayoutConstraint!
  @IBOutlet private weak var bodyView: UIView!
  @IBOutlet private weak var activityLabel: UILabel!
  @IBOutlet private weak var placeLabel: UILabel!
  @IBOutlet private weak var categoryLabel: UILabel!
  @IBOutlet private weak var categoryPill: UIView!
  @IBOutlet private weak var reasonCard: UIView!
  @IBOutlet private weak var reasonTitleLabel: UILabel!
  @IBOutlet private weak var reasonLabel: UILabel!
  @IBOutlet private weak var durationLabel: UILabel!
  @IBOutlet private weak var costLabel: UILabel!
  @IBOutlet private weak var durationRow: UIStackView!
  @IBOutlet private weak var costRow: UIStackView!
  @IBOutlet private weak var backButton: UIButton!
  @IBOutlet private weak var favoriteButton: UIButton!
  @IBOutlet private weak var walkingButton: UIButton!
  @IBOutlet private weak var mapView: MKMapView!

  var viewModel: RecommendationDetailViewModel?
  var onStartWalkingRoute: ((Place) -> Void)?
  private var photoTask: Task<Void, Never>?

  override func viewDidLoad() {
    super.viewDidLoad()
    self.configureAppearance()
    guard let viewModel = self.viewModel else { return }
    self.activityLabel.text = viewModel.title
    self.placeLabel.text = viewModel.place.name
    self.placeLabel.isHidden = viewModel.place.name == viewModel.title
    self.categoryLabel.text = viewModel.place.category
    self.categoryPill.isHidden = viewModel.place.category.isEmpty
    self.reasonCard.isHidden = viewModel.reason?.isEmpty ?? true
    self.reasonLabel.text = viewModel.reason
    if viewModel.place.recommendation == nil {
      self.reasonTitleLabel.text = "장소 소개"
    }
    self.durationLabel.text = viewModel.duration
    self.durationRow.isHidden = viewModel.duration == nil
    self.costLabel.text = viewModel.cost
    self.costRow.isHidden = viewModel.cost == nil
    self.walkingButton.isEnabled = self.onStartWalkingRoute != nil
    self.refreshFavorite()
    self.showLocation(viewModel.place)
    self.loadPhoto(viewModel.place.details?.imageURL)
  }

  override func viewWillAppear(_ animated: Bool) {
    super.viewWillAppear(animated)
    self.navigationController?.setNavigationBarHidden(true, animated: animated)
  }

  override func viewWillDisappear(_ animated: Bool) {
    super.viewWillDisappear(animated)
    if self.navigationController?.topViewController !== self {
      self.navigationController?.setNavigationBarHidden(false, animated: animated)
    }
  }

  override func viewDidDisappear(_ animated: Bool) {
    super.viewDidDisappear(animated)
    if self.isMovingFromParent || self.isBeingDismissed {
      self.photoTask?.cancel()
    }
  }

  @IBAction private func backButtonDidTap(_ sender: UIButton) {
    if let navigationController = self.navigationController,
       navigationController.viewControllers.first !== self {
      navigationController.popViewController(animated: true)
    } else {
      self.dismiss(animated: true)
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

  private func configureAppearance() {
    self.view.backgroundColor = .recommendationCanvas
    self.bodyView.backgroundColor = .recommendationCanvas
    self.bodyView.layer.cornerRadius = 22
    self.reasonCard.backgroundColor = .recommendationPaper
    self.reasonCard.layer.cornerRadius = 12
    self.categoryPill.backgroundColor = .recommendationPill
    self.categoryPill.layer.cornerRadius = 9
    self.mapView.layer.cornerRadius = 12
    self.mapView.clipsToBounds = true
    self.mapView.pointOfInterestFilter = .excludingAll
    self.mapView.delegate = self
    self.backButton.accessibilityLabel = "뒤로"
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
      self.heroHeight.constant = 130
      return
    }
    self.photoTask = Task { [weak self] in
      guard let image = await PlacePhoto.load(url), !Task.isCancelled else { return }
      self?.photoView.image = image
    }
  }
}

// MARK: - MKMapViewDelegate

extension RecommendationDetailViewController: MKMapViewDelegate {
  func mapView(_ mapView: MKMapView, viewFor annotation: any MKAnnotation) -> MKAnnotationView? {
    let reuseID = "RecommendationPin"
    let marker = mapView.dequeueReusableAnnotationView(withIdentifier: reuseID)
      as? MKMarkerAnnotationView ?? MKMarkerAnnotationView(
        annotation: annotation,
        reuseIdentifier: reuseID
      )
    marker.annotation = annotation
    marker.markerTintColor = .recommendationAccent
    marker.glyphImage = UIImage(systemName: "mappin")
    marker.titleVisibility = .hidden
    return marker
  }
}

extension UIViewController {
  func showRoutusMessage(_ title: String, message: String? = nil) {
    let alert = UIAlertController(title: title, message: message, preferredStyle: .alert)
    alert.addAction(UIAlertAction(title: "확인", style: .default))
    self.present(alert, animated: true)
  }
}
