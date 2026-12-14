import UIKit

final class FavoritePlaceCell: UITableViewCell {
  @IBOutlet private weak var photoView: UIImageView!
  @IBOutlet private weak var nameLabel: UILabel!
  @IBOutlet private weak var activityLabel: UILabel!
  @IBOutlet private weak var ratingLabel: UILabel!
  @IBOutlet private weak var distanceLabel: UILabel!
  @IBOutlet private weak var selectionView: UIImageView!

  private var photoTask: Task<Void, Never>?

  override func awakeFromNib() {
    super.awakeFromNib()
    self.backgroundColor = .clear
    self.photoView.layer.cornerRadius = 9
    self.ratingLabel.textColor = .recommendationRating
  }

  override func prepareForReuse() {
    super.prepareForReuse()
    self.photoTask?.cancel()
    self.photoView.image = PlacePhoto.placeholder
  }

  func configure(_ favorite: FavoritePlace, isEditing: Bool, isMarked: Bool) {
    let place = favorite.place
    self.nameLabel.text = place.name
    self.activityLabel.text = favorite.recommendation?.activityName
    self.activityLabel.isHidden = self.activityLabel.text?.isEmpty ?? true

    self.ratingLabel.text = place.details?.rating.map {
      "★ \($0.formatted(.number.precision(.fractionLength(1))))"
    }
    self.ratingLabel.isHidden = self.ratingLabel.text == nil
    self.distanceLabel.text = place.distanceMeters.map { self.distanceText($0) }
    self.distanceLabel.isHidden = self.distanceLabel.text == nil
    self.showSelection(isEditing: isEditing, isMarked: isMarked)

    self.photoTask?.cancel()
    self.photoView.image = PlacePhoto.placeholder
    guard let url = place.details?.imageURL else { return }
    self.photoTask = Task { [weak self] in
      guard let image = await PlacePhoto.load(url), !Task.isCancelled else { return }
      self?.photoView.image = image
    }
  }

  func showSelection(isEditing: Bool, isMarked: Bool) {
    self.selectionView.isHidden = !isEditing
    let symbol = isMarked ? "checkmark.square.fill" : "square"
    let configuration = UIImage.SymbolConfiguration(pointSize: 21, weight: .medium)
    self.selectionView.image = UIImage(systemName: symbol, withConfiguration: configuration)
    self.selectionView.tintColor = isMarked ? .recommendationTint : .tertiaryLabel
    self.accessibilityTraits = isEditing && isMarked ? [.button, .selected] : .button
  }

  private func distanceText(_ meters: Int) -> String {
    if meters < 1_000 {
      return "\(meters.formatted())m"
    }
    let kilometers = (Double(meters) / 1_000).formatted(.number.precision(.fractionLength(1)))
    return "\(kilometers)km"
  }
}
