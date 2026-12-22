import UIKit

/// 즐겨찾기 카테고리 필터에 사용하는 버튼 스타일이다.
extension UIButton.Configuration {
  /// 선택한 항목은 강조하고 제목을 가운데에 표시한다.
  ///
  /// - Parameters:
  ///   - title: 항목에 표시할 제목.
  ///   - isSelected: 사용자가 이 항목을 선택했는지 여부.
  /// - Returns: 선택 상태에 맞는 칩 버튼 설정.
  static func selectionChip(title: String, isSelected: Bool) -> Self {
    /// 선택 상태에 따라 배경색과 글자색을 지정할 버튼 설정이다.
    var configuration = Self.filled()
    configuration.title = title
    configuration.titleAlignment = .center
    configuration.cornerStyle = .medium
    configuration.contentInsets = .init(top: 4, leading: 6, bottom: 4, trailing: 6)
    configuration.baseForegroundColor = isSelected ? .routusOnAccent : .routusText
    configuration.baseBackgroundColor = isSelected ? .routusAccent : .routusPill
    return configuration
  }
}
