import UIKit

/// 즐겨찾기 목록의 카테고리 필터를 표시한다.
final class FavoritesCategoryCell: UICollectionViewCell {
  /// 필터 이름을 표시한다.
  @IBOutlet private weak var titleLabel: UILabel!

  /// 필터의 모서리와 접근성 요소를 설정한다.
  override func awakeFromNib() {
    super.awakeFromNib()
    self.contentView.layer.cornerRadius = 9
    self.isAccessibilityElement = true
  }

  /// 카테고리 이름과 활성 상태를 반영한다.
  ///
  /// - Parameters:
  ///   - title: 화면에 표시할 제목.
  ///   - isActive: 현재 적용된 카테고리인지 여부.
  func configure(title: String, isActive: Bool) {
    self.titleLabel.text = title
    self.titleLabel.textColor = isActive ? .white : .routusText
    self.contentView.backgroundColor = isActive ? .routusAccent : .routusPill
    self.accessibilityLabel = title
    self.accessibilityTraits = isActive ? [.button, .selected] : .button
  }
}
