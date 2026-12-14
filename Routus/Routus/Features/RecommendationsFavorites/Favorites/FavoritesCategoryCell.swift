import UIKit

final class FavoritesCategoryCell: UICollectionViewCell {
  @IBOutlet private weak var titleLabel: UILabel!

  override func awakeFromNib() {
    super.awakeFromNib()
    self.contentView.layer.cornerRadius = 9
    self.isAccessibilityElement = true
  }

  func configure(title: String, isActive: Bool) {
    self.titleLabel.text = title
    self.titleLabel.textColor = isActive ? .white : .routusText
    self.contentView.backgroundColor = isActive ? .routusAccent : .routusPill
    self.accessibilityLabel = title
    self.accessibilityTraits = isActive ? [.button, .selected] : .button
  }
}
