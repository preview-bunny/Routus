import UIKit

/// 저장에 성공한 하트 버튼과 창 상단에 즐겨찾기 변경 결과를 표시한다.
@MainActor
final class FavoriteToast {
  /// 재사용되거나 다시 누른 버튼에서 이전 효과만 제거하는 데 쓰는 레이어 이름이다.
  private static let effectKey = "routus.favorite"

  /// 저장 상태를 안내하고 연속으로 눌렀을 때는 최신 결과로 교체한다.
  ///
  /// - Parameters:
  ///   - saved: 변경 후 장소가 즐겨찾기에 저장되어 있으면 참이다.
  ///   - view: 변경을 요청한 화면의 루트 뷰다.
  ///   - feedbackView: 즐겨찾기를 변경한 하트 버튼이다.
  func show(saved: Bool, in view: UIView, feedbackView: UIButton?) {
    guard let window = view.window else { return }

    if let button = feedbackView, button.window === window {
      Self.stopFeedback(on: button)
      /// 저장과 해제를 서로 다른 강도로 한 번만 알린다.
      let feedback = UIImpactFeedbackGenerator(style: saved ? .light : .soft, view: button)
      feedback.impactOccurred()
      if !UIAccessibility.isReduceMotionEnabled {
        self.animateHeart(on: button, saved: saved)
      }
    }

    /// 창 상단과 VoiceOver에 같은 문구를 제공한다.
    let message = saved ? "즐겨찾기에 추가했어요" : "즐겨찾기에서 삭제했어요"
    ResultBanner(
      message: message,
      symbol: saved ? "heart.fill" : "heart",
      tint: saved ? .routusFavorite : .secondaryLabel
    )
      .show(in: view)
  }

  /// 이전 하트 효과를 지우되 버튼의 기본 터치 효과는 유지한다.
  ///
  /// - Parameter button: 다른 장소에 재사용하거나 다시 누른 버튼이다.
  static func stopFeedback(on button: UIButton) {
    button.imageView?.layer.removeAnimation(forKey: Self.effectKey)
    button.layer.sublayers?
      .filter { $0.name == Self.effectKey }
      .forEach { layer in
        layer.removeFromSuperlayer()
      }
  }

  /// 저장할 때만 하트가 살짝 튀어 오르고 해제하면 작아졌다 돌아온다.
  ///
  /// - Parameters:
  ///   - button: 상태 변경을 반영한 버튼이다.
  ///   - saved: 저장 여부다.
  private func animateHeart(on button: UIButton, saved: Bool) {
    button.layoutIfNeeded()
    guard let image = button.imageView else { return }

    /// 글래스 배경과 터치 영역은 그대로 두고 아이콘 크기만 바꾼다.
    let pop = CAKeyframeAnimation(keyPath: "transform.scale")
    pop.values = saved ? [1, 0.78, 1.2, 0.97, 1] : [1, 0.8, 1]
    pop.keyTimes = saved ? [0, 0.2, 0.51, 0.82, 1] : [0, 0.4, 1]
    pop.calculationMode = .cubic
    pop.duration = saved ? 0.48 : 0.28
    image.layer.add(pop, forKey: Self.effectKey)
    guard saved else { return }

    /// 아이콘 중심에서 여섯 방향으로 퍼지는 작은 점들을 담는다.
    let burst = CALayer()
    burst.name = Self.effectKey
    burst.frame = button.bounds
    button.layer.addSublayer(burst)
    /// 버튼 안쪽에서 입자가 사라지도록 이동 거리를 제한한다.
    let radius = min(button.bounds.width, button.bounds.height) / 2 - 2
    CATransaction.begin()
    CATransaction.setCompletionBlock { [weak burst] in
      burst?.removeFromSuperlayer()
    }
    for index in 0..<6 {
      /// 하트 주변에 고르게 배치할 각도다.
      let angle = CGFloat(index) * .pi / 3 - .pi / 2
      /// 붉은색과 연분홍색을 번갈아 표시하는 원이다.
      let dot = CALayer()
      dot.bounds = CGRect(x: 0, y: 0, width: 4, height: 4)
      dot.cornerRadius = 2
      dot.backgroundColor = index.isMultiple(of: 2)
        ? UIColor.routusFavorite.resolvedColor(with: button.traitCollection).cgColor
        : UIColor(red: 1, green: 0.56, blue: 0.65, alpha: 1).cgColor
      dot.position = CGPoint(x: burst.bounds.midX, y: burst.bounds.midY)
      dot.opacity = 0
      burst.addSublayer(dot)

      /// 하트 가장자리에서 바깥쪽으로 퍼지는 이동이다.
      let move = CABasicAnimation(keyPath: "position")
      move.isAdditive = true
      move.fromValue = CGPoint(x: cos(angle) * 10, y: sin(angle) * 10)
      move.toValue = CGPoint(x: cos(angle) * radius, y: sin(angle) * radius)
      move.timingFunction = CAMediaTimingFunction(name: .easeOut)
      /// 하트가 커지는 순간 나타난 뒤 사라지는 밝기 변화다.
      let fade = CAKeyframeAnimation(keyPath: "opacity")
      fade.values = [0, 1, 0.9, 0]
      fade.keyTimes = [0, 0.16, 0.52, 1]
      /// 이동과 밝기가 같은 시간에 끝나도록 묶는다.
      let group = CAAnimationGroup()
      group.animations = [move, fade]
      group.beginTime = CACurrentMediaTime() + 0.1
      group.duration = 0.4
      dot.add(group, forKey: Self.effectKey)
    }
    CATransaction.commit()
  }
}
