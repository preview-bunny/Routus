import UIKit

/// 스토리보드의 단일 줄 입력창에 앱 글꼴을 적용한다.
final class RoutusTextField: UITextField {
  /// 입력값과 자리 표시자에 쓰이는 기본 글꼴을 바꾼다.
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
