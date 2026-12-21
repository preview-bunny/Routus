import UIKit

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
