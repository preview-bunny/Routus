import UIKit

/// 결과 안내가 가리지 않아야 하는 상단 영역을 제공한다.
@MainActor
protocol ResultBannerPositioning: AnyObject {
  /// 현재 화면에서 결과 안내 바로 위에 놓이는 뷰다.
  var resultBannerReferenceView: UIView? { get }
}

/// 즐겨찾기와 활동 처리 결과를 같은 위치와 모양으로 잠시 보여 준다.
@MainActor
struct ResultBanner {
  /// 화면에 표시하고 VoiceOver로 읽을 결과다.
  let message: String
  /// 결과에 맞는 시스템 아이콘의 이름이다.
  let symbol: String
  /// 아이콘에 적용할 의미별 색상이다.
  let tint: UIColor

  /// 서로 다른 화면에서 요청해도 같은 창에 하나만 남기는 안내 뷔다.
  private final class Banner: UIStackView {}

  /// 현재 창에 최신 결과만 남기고 음성으로도 전달한다.
  ///
  /// - Parameter view: 결과가 전달될 화면이나 해당 화면이 속한 창이다.
  func show(in view: UIView) {
    guard let window = (view as? UIWindow) ?? view.window else { return }

    window.subviews.compactMap { $0 as? Banner }.forEach { $0.removeFromSuperview() }

    /// 시스템의 글자 크기 설정을 따르는 안내 레이블이다.
    let label = UILabel()
    label.text = self.message
    label.textColor = .label
    label.font = AppFont.preferred(.subheadline)
    label.adjustsFontForContentSizeCategory = true
    label.numberOfLines = 0
    label.isAccessibilityElement = false

    /// 글자 크기와 관계없이 같은 위치에 표시하는 장식용 아이콘이다.
    let icon = UIImageView(image: UIImage(systemName: self.symbol))
    icon.contentMode = .scaleAspectFit
    icon.tintColor = self.tint
    icon.isAccessibilityElement = false
    /// 지도와 사진 위에서도 읽을 수 있는 밝거나 어두운 시스템 배경의 안내다.
    let toast = Banner(arrangedSubviews: [icon, label])
    toast.accessibilityIdentifier = "result.banner"
    toast.alignment = .center
    toast.spacing = 8
    if !UIAccessibility.isReduceTransparencyEnabled {
      /// 화면의 밝기에 맞춰 배경이 바뀌는 캡슐이다.
      let glass = UIVisualEffectView(effect: UIGlassEffect())
      glass.contentView.backgroundColor = UIColor.systemBackground.withAlphaComponent(0.75)
      glass.frame = toast.bounds
      glass.autoresizingMask = [.flexibleWidth, .flexibleHeight]
      glass.layer.cornerRadius = 22
      glass.clipsToBounds = true
      toast.insertSubview(glass, at: 0)
    } else {
      toast.backgroundColor = .secondarySystemGroupedBackground
    }
    toast.isLayoutMarginsRelativeArrangement = true
    toast.directionalLayoutMargins = .init(top: 10, leading: 16, bottom: 10, trailing: 18)
    toast.layer.cornerRadius = 22
    toast.layer.shadowOpacity = 0.08
    toast.layer.shadowOffset = CGSize(width: 0, height: 3)
    toast.layer.shadowRadius = 10
    toast.isUserInteractionEnabled = false
    toast.translatesAutoresizingMaskIntoConstraints = false

    /// 모달 시트 높이와 무관하게 안전 영역 안에서 상단 제목과 버튼 아래에 띄운다.
    let guide = window.safeAreaLayoutGuide
    /// 화면 전환으로 기준 뷰가 사라져도 창에 남는 안내의 위치를 유지한다.
    let topInset = self.topInset(in: window, source: view)
    window.addSubview(toast)
    NSLayoutConstraint.activate([
      icon.widthAnchor.constraint(equalToConstant: 24),
      icon.heightAnchor.constraint(equalToConstant: 24),
      toast.centerXAnchor.constraint(equalTo: guide.centerXAnchor),
      toast.leadingAnchor.constraint(greaterThanOrEqualTo: guide.leadingAnchor, constant: 16),
      toast.topAnchor.constraint(equalTo: guide.topAnchor, constant: topInset),
    ])
    UIAccessibility.post(notification: .announcement, argument: self.message)

    toast.alpha = 0
    UIView.animate(withDuration: 0.15) { toast.alpha = 1 }
    Task { [weak toast] in
      // 대기 중 취소돼도 화면에 남은 알림은 제거한다.
      try? await Task.sleep(for: .seconds(1.45))

      guard let toast, toast.superview != nil else { return }

      UIView.animate(withDuration: 0.2) {
        toast.alpha = 0
      } completion: { _ in
        toast.removeFromSuperview()
      }
    }
  }

  /// 상단 조작 영역의 실제 높이에 16pt 여백을 더한다.
  ///
  /// - Parameters:
  ///   - window: 결과 안내를 표시할 창이다.
  ///   - source: 안내를 요청한 화면의 뷰 또는 창이다.
  /// - Returns: 창의 상단 안전 영역에서 안내까지의 거리다. 단위는 포인트다.
  private func topInset(in window: UIWindow, source: UIView) -> CGFloat {
    /// 하단 시트에서 요청한 경우에도 뒤쪽 탭의 검색창을 기준으로 삼는다.
    let root = window.rootViewController
    /// 현재 선택한 탭 또는 단독 화면이다.
    let selected = (root as? UITabBarController)?.selectedViewController ?? root
    /// 현재 화면을 관리하는 내비게이션 컨트롤러다.
    let navigation = selected as? UINavigationController
    /// 전체 화면으로 열린 상세 화면은 자체 상단 버튼을 우선한다.
    let current = navigation?.topViewController ?? selected

    /// 현재 화면에서 안내가 가리면 안 되는 마지막 요소다.
    let reference = (source.next as? ResultBannerPositioning)?.resultBannerReferenceView
      ?? (current as? ResultBannerPositioning)?.resultBannerReferenceView
      ?? navigation.flatMap { $0.isNavigationBarHidden ? nil : $0.navigationBar }

    /// 검색창이나 내비게이션 바와 구분되는 공통 여백이다.
    let spacing: CGFloat = 16
    guard
      let reference,
      reference.window === window,
      !reference.isHidden
    else {
      return 52 + spacing
    }

    /// 창 좌표로 환산한 상단 요소의 하단 위치다.
    let bottom = reference.convert(reference.bounds, to: window).maxY
    return max(0, bottom - window.safeAreaInsets.top) + spacing
  }
}
