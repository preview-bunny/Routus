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

  /// 현재 창에 최신 결과만 남기고 음성으로도 전달한다.
  ///
  /// - Parameters:
  ///   - view: 결과가 전달될 화면이나 해당 화면이 속한 창이다.
  ///   - isActivityComplete: 활동 저장에 성공해 탐험가를 표시할지 여부다.
  func show(in view: UIView, isActivityComplete: Bool = false) {
    guard let window = (view as? UIWindow) ?? view.window else { return }

    /// 여러 화면에서 공유하는 결과 안내의 레이아웃이다.
    let storyboard = UIStoryboard(name: "ResultBanner", bundle: nil)
    guard
      let toast = storyboard.instantiateInitialViewController()?.view as? ResultBannerView
    else {
      assertionFailure("ResultBanner 스토리보드의 시작 뷰를 확인하세요.")
      return
    }

    window.subviews.compactMap { $0 as? ResultBannerView }.forEach { $0.removeFromSuperview() }

    toast.configure(result: self, isActivityComplete: isActivityComplete)
    toast.topSpacing.constant = self.topInset(in: window, source: view)

    // 시트가 닫혀도 안내가 남도록 현재 창에 연결한다.
    toast.frame = window.bounds
    toast.alpha = 0
    window.addSubview(toast)
    toast.layoutIfNeeded()
    UIAccessibility.post(notification: .announcement, argument: self.message)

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

/// 창 위에서 활동 완료 캐릭터 또는 일반 결과 아이콘과 문구를 표시한다.
final class ResultBannerView: UIView {
  /// 화면마다 달라지는 상단 조작 영역 아래의 여백이다.
  @IBOutlet weak var topSpacing: NSLayoutConstraint!
  /// 결과 안내의 그림자를 표시하는 영역이다.
  @IBOutlet private weak var card: UIView!
  /// 투명도 줄이기 설정을 반영하는 배경이다.
  @IBOutlet private weak var glass: UIVisualEffectView!
  /// 일반 처리 결과를 표시하는 시스템 아이콘이다.
  @IBOutlet private weak var icon: UIImageView!
  /// 활동 저장에 성공할 때만 보여 주는 탐험가다.
  @IBOutlet private weak var explorer: UIImageView!
  /// 처리 결과를 설명하는 문구다.
  @IBOutlet private weak var messageLabel: UILabel!

  /// 처리 결과와 접근성 설정에 맞춰 안내 내용을 갱신한다.
  ///
  /// - Parameters:
  ///   - result: 안내 문구와 시스템 아이콘 정보다.
  ///   - isActivityComplete: 활동 완료 캐릭터를 표시할지 여부다.
  func configure(result: ResultBanner, isActivityComplete: Bool) {
    self.explorer.isHidden = !isActivityComplete
    self.icon.isHidden = isActivityComplete
    self.icon.image = UIImage(systemName: result.symbol)
    self.icon.tintColor = result.tint
    self.messageLabel.text = result.message
    self.messageLabel.font = AppFont.preferred(.subheadline)
    self.messageLabel.isAccessibilityElement = false

    self.card.accessibilityIdentifier = "result.banner"
    self.card.applyRoutusBorder(lightShadow: 0.08)
    self.card.layer.shadowOffset = CGSize(width: 0, height: 3)
    self.card.layer.shadowRadius = 10

    if UIAccessibility.isReduceTransparencyEnabled {
      self.glass.isHidden = true
      self.card.backgroundColor = .secondarySystemGroupedBackground
    } else {
      self.glass.effect = UIGlassEffect()
      self.glass.contentView.backgroundColor = UIColor.routusFloating.withAlphaComponent(0.75)
    }
  }
}
