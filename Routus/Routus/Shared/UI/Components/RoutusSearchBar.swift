import UIKit

/// 검색창 내부의 시스템 입력 필드에 앱 글꼴을 적용한다.
final class RoutusSearchBar: UISearchBar {
  /// 검색 입력값과 자리 표시자에 쓰이는 기본 글꼴을 바꾼다.
  override func awakeFromNib() {
    super.awakeFromNib()
    guard let original = self.searchTextField.font else { return }

    self.searchTextField.font = AppFont.matching(
      original,
      face: .light,
      scales: self.searchTextField.adjustsFontForContentSizeCategory,
      compatibleWith: self.traitCollection
    )
  }
}
