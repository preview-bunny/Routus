import UIKit

/// 라이트 모드에서는 글래스, 다크 모드에서는 세이지 배경으로 주요 동작을 강조한다.
final class ProminentGlassButton: GlassButton {
  /// 밝은 세이지 위의 글자와 아이콘 색을 유지하는 버튼 설정이다.
  override var glassStyle: UIButton.Configuration {
    // 강조 글래스는 다크 모드에서 제목을 흰색으로 덮어쓴다.
    /// 현재 화면 모드에서 사용할 버튼의 바탕 스타일이다.
    var configuration: UIButton.Configuration = self.traitCollection.userInterfaceStyle == .dark
      ? .filled() : .prominentGlass()
    configuration.baseBackgroundColor = .routusAccent
    configuration.baseForegroundColor = .routusOnAccent
    return configuration
  }

  /// 화면을 다시 열지 않아도 선택한 테마를 반영한다.
  override func awakeFromNib() {
    super.awakeFromNib()
    self.registerForTraitChanges([UITraitUserInterfaceStyle.self]) {
      (button: ProminentGlassButton, _: UITraitCollection) in
      // 추천 상세에서 보조 동작으로 전환된 길찾기 버튼은 그대로 둔다.
      guard button.configuration?.baseBackgroundColor != nil else { return }

      button.applyGlassStyle()
    }
  }
}
