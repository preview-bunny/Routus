import UIKit

/// 즐겨찾기 변경 결과를 현재 창의 안전 영역 상단에 잠시 표시한다.
@MainActor
final class FavoriteToast {
  /// 저장 상태를 안내하고, 연속으로 눌렀을 때는 최신 결과로 교체한다.
  ///
  /// - Parameters:
  ///   - saved: 변경 후 장소가 즐겨찾기에 저장되어 있으면 참.
  ///   - view: 변경을 요청한 화면의 루트 뷰.
  ///   - feedbackView: 성공 시 진동을 전달할 뷰다. 생략하면 안내만 표시한다.
  func show(saved: Bool, in view: UIView, feedbackView: UIView? = nil) {
    guard view.window != nil else { return }
    if let feedbackView {
      /// 저장은 가볍게, 해제는 부드럽게 구분해 한 번만 진동한다.
      let feedback = UIImpactFeedbackGenerator(style: saved ? .light : .soft, view: feedbackView)
      feedback.impactOccurred()
    }

    /// 즐겨찾기 상태를 알리는 문구다.
    let message = saved ? "즐겨찾기에 추가했어요" : "즐겨찾기를 취소했어요"
    ResultBanner.show(message, in: view) { self.showHeart(in: $0, saved: saved) }
  }

  /// 저장 시 하트가 커졌다 돌아오고 해제 시 중앙을 따라 두 조각으로 벌어진다.
  ///
  /// - Parameters:
  ///   - icon: 하트를 그릴 24포인트 정사각형 영역.
  ///   - saved: 즐겨찾기 추가이면 참, 해제이면 거짓.
  private func showHeart(in icon: UIView, saved: Bool) {
    /// 동작 줄이기를 사용하면 정지된 최종 상태만 표시한다.
    let reduceMotion = UIAccessibility.isReduceMotionEnabled
    /// 두 조각이 같은 윤곽을 공유하도록 한 심벌을 사용한다.
    let image = UIImage(systemName: "heart.fill")
    for side: CGFloat in saved ? [0] : [-1, 1] {
      /// 추가 시 전체 하트, 해제 시 왼쪽 또는 오른쪽 조각이다.
      let heart = UIImageView(image: image)
      heart.frame = CGRect(x: 1, y: 1, width: 22, height: 22)
      heart.contentMode = .scaleAspectFit
      heart.tintColor = .systemRed
      icon.addSubview(heart)
      if saved {
        if !reduceMotion { heart.addSymbolEffect(.bounce) }
        return
      }

      /// 두 조각이 처음에는 빈틈없이 맞닿는 지그재그 경계다.
      let path = UIBezierPath()
      path.move(to: CGPoint(x: 12, y: 0))
      path.addLine(to: CGPoint(x: 9, y: 10))
      path.addLine(to: CGPoint(x: 13, y: 13))
      path.addLine(to: CGPoint(x: 10, y: 22))
      /// 조각의 바깥쪽 경계다.
      let edge: CGFloat = side < 0 ? 0 : 22
      path.addLine(to: CGPoint(x: edge, y: 22))
      path.addLine(to: CGPoint(x: edge, y: 0))
      path.close()
      /// 하트에서 해당 조각만 드러내는 마스크다.
      let mask = CAShapeLayer()
      mask.frame = heart.bounds
      mask.path = path.cgPath
      heart.layer.mask = mask

      /// 가운데 틈을 열고 각 조각을 바깥쪽으로 살짝 기울인다.
      let split = {
        heart.transform = CGAffineTransform(translationX: side * 2, y: 0)
          .rotated(by: side * 0.12)
      }
      if reduceMotion {
        split()
      } else {
        UIView.animate(withDuration: 0.32, delay: 0.18, options: .curveEaseOut, animations: split)
      }
    }
  }
}

/// 즐겨찾기와 활동 처리 결과를 같은 위치와 모양으로 잠시 보여 준다.
@MainActor
enum ResultBanner {
  /// 서로 다른 화면에서 요청해도 같은 창에 하나만 남기는 안내 뷔다.
  private final class Banner: UIStackView {}

  /// 현재 창에 최신 결과만 남기고 음성으로도 전달한다.
  ///
  /// - Parameters:
  ///   - message: 처리 결과를 설명하는 문구다.
  ///   - view: 결과를 표시할 창에 연결된 화면이다.
  ///   - configureIcon: 아이콘 영역에 동작별 그림을 넣는다.
  static func show(_ message: String, in view: UIView, configureIcon: (UIView) -> Void) {
    guard let window = view.window else { return }
    window.subviews.compactMap { $0 as? Banner }.forEach { $0.removeFromSuperview() }

    /// 시스템의 글자 크기 설정을 따르는 안내 레이블이다.
    let label = UILabel()
    label.text = message
    label.textColor = .label
    label.font = AppFont.preferred(.subheadline)
    label.adjustsFontForContentSizeCategory = true
    label.numberOfLines = 0
    label.isAccessibilityElement = false

    /// 그림이 움직여도 안내 문구의 위치를 고정하는 영역이다.
    let icon = UIView()
    /// 지도와 사진 위에서도 읽을 수 있는 밝거나 어두운 시스템 배경의 안내다.
    let toast = Banner(arrangedSubviews: [icon, label])
    toast.alignment = .center
    toast.spacing = 8
    toast.backgroundColor = .secondarySystemGroupedBackground
    toast.isLayoutMarginsRelativeArrangement = true
    toast.directionalLayoutMargins = .init(top: 10, leading: 16, bottom: 10, trailing: 18)
    toast.layer.cornerRadius = 22
    toast.layer.shadowOpacity = 0.16
    toast.layer.shadowOffset = CGSize(width: 0, height: 3)
    toast.layer.shadowRadius = 10
    toast.isUserInteractionEnabled = false
    toast.translatesAutoresizingMaskIntoConstraints = false

    /// 모달 시트 높이와 무관하게 현재 창의 안전 영역을 사용한다.
    let guide = window.safeAreaLayoutGuide
    window.addSubview(toast)
    NSLayoutConstraint.activate([
      icon.widthAnchor.constraint(equalToConstant: 24),
      icon.heightAnchor.constraint(equalToConstant: 24),
      toast.centerXAnchor.constraint(equalTo: guide.centerXAnchor),
      toast.leadingAnchor.constraint(greaterThanOrEqualTo: guide.leadingAnchor, constant: 16),
      toast.topAnchor.constraint(equalTo: guide.topAnchor, constant: 8),
    ])
    configureIcon(icon)
    UIAccessibility.post(notification: .announcement, argument: message)

    toast.alpha = 0
    UIView.animate(withDuration: 0.15) { toast.alpha = 1 }
    Task { [weak toast] in
      try? await Task.sleep(for: .seconds(1.65))
      guard let toast, toast.superview != nil else { return }
      UIView.animate(withDuration: 0.2) {
        toast.alpha = 0
      } completion: { _ in
        toast.removeFromSuperview()
      }
    }
  }
}
