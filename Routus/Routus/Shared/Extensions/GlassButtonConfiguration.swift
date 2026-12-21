import UIKit

/// 스토리보드의 제목·아이콘과 색을 사용해 Liquid Glass를 구성한다.
class GlassButton: RoutusButton {
  /// 이 버튼에 사용할 기본 글래스 설정이다.
  var glassStyle: UIButton.Configuration { .glass() }

  /// 스토리보드에서 구성한 버튼에 시스템 글래스 재질을 적용한다.
  override func awakeFromNib() {
    super.awakeFromNib()
    guard let original = self.configuration else { return }

    /// 버튼에 표시할 새 시스템 글래스 설정이다.
    var glass = self.glassStyle
    glass.title = original.title ?? self.title(for: .normal)
    glass.subtitle = original.subtitle
    glass.image = original.image ?? self.image(for: .normal)
    glass.preferredSymbolConfigurationForImage = original.preferredSymbolConfigurationForImage
    glass.imagePlacement = original.imagePlacement
    glass.imagePadding = original.imagePadding
    glass.titleAlignment = original.titleAlignment
    glass.titleLineBreakMode = original.titleLineBreakMode
    glass.cornerStyle = original.cornerStyle
    glass.contentInsets = original.contentInsets
    glass.baseForegroundColor = original.baseForegroundColor
    glass.baseBackgroundColor = original.baseBackgroundColor ?? glass.baseBackgroundColor
    self.configuration = glass
  }
}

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
    configuration.baseForegroundColor = isSelected ? .white : .routusText
    configuration.baseBackgroundColor = isSelected ? .routusAccent : .routusPill
    return configuration
  }
}

/// 스토리보드 카드 위에 터치 중에만 Liquid Glass를 표시하는 버튼이다.
final class GlassPressButton: RoutusButton {
  /// 버튼 영역에 표시하는 일시적인 시스템 글래스 뷰다.
  private let pressEffectView = UIVisualEffectView()

  /// 스토리보드에서 지정한 카드 모양에 맞춰 눌림 효과 영역을 설정한다.
  override func awakeFromNib() {
    super.awakeFromNib()
    self.pressEffectView.isUserInteractionEnabled = false
    self.pressEffectView.frame = self.bounds
    self.pressEffectView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
    self.insertSubview(self.pressEffectView, at: 0)
  }

  /// 카드의 스토리보드 모서리 크기를 눌림 효과와 맞춘다.
  override func layoutSubviews() {
    super.layoutSubviews()
    /// 스토리보드에서 정한 카드의 모서리 반경이다.
    let radius = self.superview?.layer.cornerRadius ?? 0
    self.pressEffectView.cornerConfiguration = .corners(radius: .fixed(Double(radius)))
  }

  /// 터치가 시작되면 글래스를 표시하고 손을 떼거나 터치가 취소되면 제거한다.
  override var isHighlighted: Bool {
    didSet {
      guard self.isHighlighted != oldValue else { return }

      /// 움직임 줄이기 설정에 따라 즉시 적용하거나 짧게 전환할 글래스 효과다.
      let effect = self.isHighlighted ? UIGlassEffect() : nil
      UIView.animate(
        withDuration: UIAccessibility.isReduceMotionEnabled ? 0 : 0.18,
        delay: 0,
        options: [.allowUserInteraction, .beginFromCurrentState]
      ) {
        self.pressEffectView.effect = effect
      }
    }
  }
}
