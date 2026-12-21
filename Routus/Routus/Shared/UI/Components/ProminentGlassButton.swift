import UIKit

/// 화면의 주요 행동을 강조하는 스토리보드 버튼이다.
final class ProminentGlassButton: GlassButton {
  /// 앱의 강조색을 기본값으로 사용하는 강조 글래스 설정이다.
  override var glassStyle: UIButton.Configuration {
    /// 제목과 아이콘을 붙이기 전의 강조 글래스 설정이다.
    var configuration = UIButton.Configuration.prominentGlass()
    configuration.baseBackgroundColor = .routusAccent
    return configuration
  }
}
