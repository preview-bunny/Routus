import UIKit

/// 최근 검색어 한 줄.
final class RecentSearchCell: UITableViewCell {
  static let reuseIdentifier = "RecentSearchCell"

  @IBOutlet private weak var titleLabel: UILabel!

  override func awakeFromNib() {
    super.awakeFromNib()
    self.backgroundColor = .clear
  }

  func configure(with keyword: String) {
    self.titleLabel.text = keyword
    self.isAccessibilityElement = true
    self.accessibilityLabel = "최근 검색어 \(keyword)"
    self.accessibilityHint = "이 검색어로 다시 검색합니다"
    self.accessibilityTraits = .button
  }
}
