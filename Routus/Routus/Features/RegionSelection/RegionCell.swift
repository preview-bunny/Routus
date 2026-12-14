import UIKit

/// 지역 선택 시트의 결과 한 줄.
final class RegionCell: UITableViewCell {
  static let reuseIdentifier = "RegionCell"

  @IBOutlet private weak var nameLabel: UILabel!
  @IBOutlet private weak var subtitleLabel: UILabel!

  override func awakeFromNib() {
    super.awakeFromNib()
    self.backgroundColor = .clear
  }

  func configure(with region: SearchRegion) {
    self.nameLabel.text = region.name
    self.subtitleLabel.text = region.subtitle
    self.subtitleLabel.isHidden = region.subtitle == nil
    self.isAccessibilityElement = true
    self.accessibilityLabel = [region.name, region.subtitle]
      .compactMap { $0 }
      .joined(separator: ", ")
    self.accessibilityHint = "이 지역을 검색 기준으로 선택합니다"
    self.accessibilityTraits = .button
  }
}
