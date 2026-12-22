import UIKit

/// 스토리보드가 지정한 텍스트 스타일을 앱 글꼴로 표시하는 레이블이다.
final class RoutusLabel: UILabel {
  /// 스토리보드에서 불러온 크기와 Dynamic Type 설정을 적용한다.
  override func awakeFromNib() {
    super.awakeFromNib()
    self.font = AppFont.matching(
      self.font,
      scales: self.adjustsFontForContentSizeCategory,
      compatibleWith: self.traitCollection
    )
  }
}
