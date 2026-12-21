import UIKit

/// 선택 컨트롤의 텍스트를 앱 글꼴로 표시한다.
final class RoutusSegmentedControl: UISegmentedControl {
  /// 선택 여부에 따라 기존 텍스트 속성을 유지하며 글꼴을 적용한다.
  override func awakeFromNib() {
    super.awakeFromNib()
    for state in [UIControl.State.normal, .selected] {
      /// 현재 상태에서 사용 중인 글자 속성이다.
      var attributes = self.titleTextAttributes(for: state) ?? [:]

      /// UIKit이 제공하는 상태별 기본 글꼴이다.
      let original = attributes[.font] as? UIFont
        ?? .systemFont(ofSize: 13, weight: state == .selected ? .semibold : .medium)

      attributes[.font] = AppFont.matching(
        original,
        face: state == .selected ? .bold : .light
      )
      self.setTitleTextAttributes(attributes, for: state)
    }
  }

  /// 상태별 제목 글꼴을 유지하면서 제목 색을 바꾼다.
  ///
  /// - Parameters:
  ///   - color: 제목에 사용할 색이다.
  ///   - state: 색을 적용할 컨트롤 상태다.
  func setTitleColor(_ color: UIColor, for state: UIControl.State) {
    /// 지정한 상태의 제목 글꼴과 기타 속성이다.
    var attributes = self.titleTextAttributes(for: state) ?? [:]
    attributes[.foregroundColor] = color
    self.setTitleTextAttributes(attributes, for: state)
  }
}
