import UIKit

final class FavoritePlaceCell: UITableViewCell {
  @IBOutlet private weak var photoView: UIImageView!
  @IBOutlet private weak var nameLabel: UILabel!
  @IBOutlet private weak var activityLabel: UILabel!
  @IBOutlet private weak var categoryLabel: UILabel!

  private var photoTask: Task<Void, Never>?

  override func prepareForReuse() {
    super.prepareForReuse()
    self.photoTask?.cancel()
    self.photoView.image = PlacePhoto.placeholder
  }

  func configure(_ favorite: FavoritePlace) {
    self.photoTask?.cancel()
    self.nameLabel.text = favorite.place.name
    self.activityLabel.text = favorite.recommendation?.activityName
    self.activityLabel.isHidden = self.activityLabel.text?.isEmpty ?? true
    self.categoryLabel.text = favorite.place.category
    self.photoView.image = PlacePhoto.placeholder
    self.photoView.layer.cornerRadius = 12

    guard let url = favorite.place.details?.imageURL else { return }
    self.photoTask = Task { [weak self] in
      guard let image = await PlacePhoto.load(url), !Task.isCancelled else { return }
      self?.photoView.image = image
    }
  }
}
