import UIKit

/// 즐겨찾기 목록의 카테고리 필터를 표시한다.
final class FavoritesCategoryCell: UICollectionViewCell {
  /// 필터 이름을 표시한다.
  @IBOutlet private weak var filterButton: UIButton!

  /// 셀을 카테고리 필터의 접근성 요소로 지정한다.
  override func awakeFromNib() {
    super.awakeFromNib()
    self.isAccessibilityElement = true
    self.filterButton.isAccessibilityElement = false
    self.filterButton.titleLabel?.adjustsFontSizeToFitWidth = true
    self.filterButton.titleLabel?.minimumScaleFactor = 0.75
  }

  /// 카테고리 이름과 활성 상태를 반영한다.
  ///
  /// - Parameters:
  ///   - title: 화면에 표시할 제목.
  ///   - isActive: 현재 적용된 카테고리인지 여부.
  ///   - animated: 스타일 변경을 애니메이션으로 표시할지 여부.
  func configure(title: String, isActive: Bool, animated: Bool = false) {
    self.accessibilityLabel = title
    self.accessibilityTraits = isActive ? [.button, .selected] : .button
    /// 선택 상태에 맞는 버튼 설정이다.
    var configuration = UIButton.Configuration.selectionChip(title: title, isSelected: isActive)
    configuration.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer {
      [weak self] incoming in
      /// 필터 제목에 적용할 Dynamic Type 글꼴 속성이다.
      var attributes = incoming
      attributes.font = UIFont.preferredFont(
        forTextStyle: .footnote,
        compatibleWith: self?.traitCollection
      )
      return attributes
    }
    if animated && !UIAccessibility.isReduceMotionEnabled {
      UIView.transition(
        with: self.filterButton,
        duration: 0.22,
        options: [.transitionCrossDissolve, .beginFromCurrentState, .allowUserInteraction]
      ) {
        self.filterButton.configuration = configuration
      }
    } else {
      self.filterButton.configuration = configuration
    }
  }
}
