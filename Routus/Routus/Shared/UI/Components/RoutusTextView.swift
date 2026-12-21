import UIKit

/// 스토리보드의 여러 줄 입력창에 앱 글꼴을 적용한다.
final class RoutusTextView: UITextView {
  /// 여러 줄 입력창의 글자 크기와 접근성 설정을 유지하며 글꼴을 바꾼다.
  override func awakeFromNib() {
    super.awakeFromNib()
    guard let original = self.font else { return }

    self.font = AppFont.matching(
      original,
      scales: self.adjustsFontForContentSizeCategory,
      compatibleWith: self.traitCollection
    )
  }
}
