import UIKit

/// 스토리보드의 제목·아이콘과 색을 사용해 Liquid Glass를 구성한다.
class GlassButton: RoutusButton {
  /// 이 버튼에 사용할 기본 글래스 설정이다.
  var glassStyle: UIButton.Configuration { .glass() }

  /// 스토리보드에서 구성한 버튼에 시스템 글래스 재질을 적용한다.
  override func awakeFromNib() {
    super.awakeFromNib()
    self.applyGlassStyle()
  }

  /// 현재 제목과 아이콘, 로딩 상태를 유지하며 버튼의 표시 방식을 갱신한다.
  func applyGlassStyle() {
    guard let original = self.configuration else { return }

    /// 버튼에 표시할 새 시스템 글래스 설정이다.
    var glass = self.glassStyle
    glass.title = original.title ?? self.title(for: .normal)
    glass.subtitle = original.subtitle
    glass.showsActivityIndicator = original.showsActivityIndicator
    glass.image = original.image ?? self.image(for: .normal)
    glass.preferredSymbolConfigurationForImage = original.preferredSymbolConfigurationForImage
    glass.imagePlacement = original.imagePlacement
    glass.imagePadding = original.imagePadding
    glass.titleAlignment = original.titleAlignment
    glass.titleLineBreakMode = original.titleLineBreakMode
    glass.cornerStyle = original.cornerStyle
    glass.contentInsets = original.contentInsets
    glass.baseForegroundColor = original.baseForegroundColor ?? glass.baseForegroundColor
    glass.baseBackgroundColor = original.baseBackgroundColor ?? glass.baseBackgroundColor
    self.configuration = glass
  }
}
