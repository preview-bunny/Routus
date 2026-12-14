import UIKit

final class RecommendationPreviewCell: UITableViewCell {
  @IBOutlet private weak var photoView: UIImageView!
  @IBOutlet private weak var titleLabel: UILabel!
  @IBOutlet private weak var placeLabel: UILabel!
  @IBOutlet private weak var estimateLabel: UILabel!

  @IBOutlet private weak var favoriteButton: UIButton!
  var onToggleFavorite: (() -> Void)?

  @IBAction private func favoriteButtonDidTap(_ sender: UIButton) {
    self.onToggleFavorite?()
  }

  func displayFavorite(_ saved: Bool) {
    self.favoriteButton.tintColor = .systemRed
    self.favoriteButton.setImage(UIImage(systemName: saved ? "heart.fill" : "heart"), for: .normal)
    self.favoriteButton.accessibilityLabel = saved ? "즐겨찾기 취소" : "즐겨찾기 저장"
  }

  private var photoTask: Task<Void, Never>?

  override func awakeFromNib() {
    super.awakeFromNib()
    self.backgroundColor = .clear
    self.photoView.layer.cornerRadius = 10
  }

  override func prepareForReuse() {
    super.prepareForReuse()
    self.photoTask?.cancel()
    self.photoView.image = PlacePhoto.placeholder
  }

  func configure(with place: Place) {
    self.titleLabel.text = place.recommendation?.activityName ?? place.name
    self.placeLabel.text = place.recommendation == nil
      ? place.category
      : "\(place.name) · \(place.category)"
    self.estimateLabel.text = self.estimate(for: place.recommendation)
    self.estimateLabel.isHidden = self.estimateLabel.text?.isEmpty ?? true
    self.loadPhoto(place.details?.imageURL)
  }

  private func estimate(for recommendation: Recommendation?) -> String {
    let duration = recommendation?.estimatedDurationSeconds.map { seconds in
      "약 \(Int((Double(seconds) / 60).rounded(.up)))분"
    }
    let cost = recommendation?.estimatedCostKRWPerPerson.map { cost in
      "1인 \(cost.formatted())원"
    }
    return [duration, cost].compactMap { $0 }.joined(separator: " · ")
  }

  private func loadPhoto(_ url: URL?) {
    self.photoTask?.cancel()
    self.photoView.image = PlacePhoto.placeholder
    guard let url else { return }
    self.photoTask = Task { [weak self] in
      guard let image = await PlacePhoto.load(url), !Task.isCancelled else { return }
      self?.photoView.image = image
    }
  }
}
