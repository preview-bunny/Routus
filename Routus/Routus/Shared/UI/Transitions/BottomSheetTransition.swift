import UIKit

/// 중간 높이인 커스텀 시트 바깥의 터치를 원래 화면에 전달한다.
final class BottomSheetWindow: UIWindow {
  /// 현재 터치 전달 여부를 판단할 시트 프레젠테이션이다.
  fileprivate weak var activeSheet: BottomSheetPresentationController?

  /// 시트가 가리지 않는 지도에서 터치를 받은 뷰를 찾는다.
  ///
  /// - Parameters:
  ///   - point: 창 좌표계의 터치 위치다.
  ///   - event: UIKit 터치 이벤트다.
  /// - Returns: 터치를 처리할 뷰다.
  override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
    if let target = self.activeSheet?.backgroundHit(at: point, in: self, event: event) {
      return target
    }
    return super.hitTest(point, with: event)
  }
}

/// 검색과 추천 목록을 화면 좌우 및 하단에 붙여 표시한다.
final class BottomSheetTransition: NSObject {
  /// 결과 시트가 멈추는 두 높이다.
  enum Height {
    /// 지도를 조작할 수 있는 중간 높이다.
    case medium
    /// 목록에 집중할 수 있는 큰 높이다.
    case large
  }

  /// 상태 표시줄과 큰 시트 사이의 여백(포인트)이다.
  private static let topSpacing: CGFloat = 12
  /// 시트 위쪽에만 적용하는 모서리 반경(포인트)이다.
  static let cornerRadius: CGFloat = 24

  /// 현재 선택한 시트 높이다.
  private(set) var height: Height = .medium
  /// 중간 높이에서 시트를 아래로 끌었을 때 실행한다.
  var onClose: (() -> Void)?

  /// 안전 영역을 가리지 않는 큰 시트 높이를 계산한다.
  ///
  /// - Parameter container: 시트를 배치하는 화면 영역이다.
  /// - Returns: 하단부터 계산한 최대 높이(포인트)다.
  fileprivate static func maximumHeight(in container: UIView) -> CGFloat {
    max(0, container.bounds.height - container.safeAreaInsets.top - Self.topSpacing)
  }

  /// 중간 높이에서도 목록과 헤더가 표시될 공간을 확보한다.
  ///
  /// - Parameter container: 시트를 배치하는 화면 영역이다.
  /// - Returns: 중간 단계의 시트 높이(포인트)다.
  static func mediumHeight(in container: UIView) -> CGFloat {
    /// 상단 여백을 제외한 최대 높이(포인트)다.
    let maximum = Self.maximumHeight(in: container)
    return min(maximum, max(260, maximum * 0.52))
  }

  /// 이 전환 객체를 사용하는 시트를 설정한다.
  ///
  /// - Parameters:
  ///   - controller: 아래에 표시할 콘텐츠 화면이다.
  ///   - height: 처음 표시할 시트 높이다.
  func configure(_ controller: UIViewController, height: Height = .medium) {
    self.height = height
    controller.modalPresentationStyle = .custom
    controller.transitioningDelegate = self
  }

  /// 제스처가 선택한 높이를 저장한다.
  ///
  /// - Parameter height: 사용자가 선택한 시트 높이다.
  fileprivate func setHeight(_ height: Height) {
    self.height = height
  }
}

/// UIKit에 시트의 배치와 전환 애니메이션을 제공한다.
extension BottomSheetTransition: UIViewControllerTransitioningDelegate {
  /// 화면 가장자리에 붙는 프레젠테이션을 만든다.
  ///
  /// - Parameters:
  ///   - presented: 시트 콘텐츠 화면이다.
  ///   - presenting: 시트를 표시할 화면이다.
  ///   - source: 시트 표시를 요청한 화면이다.
  /// - Returns: 시트 크기와 드래그를 관리하는 객체다.
  func presentationController(
    forPresented presented: UIViewController,
    presenting: UIViewController?,
    source: UIViewController
  ) -> UIPresentationController? {
    BottomSheetPresentationController(
      presentedViewController: presented,
      presenting: presenting,
      sheet: self
    )
  }

  /// 시트가 화면 아래에서 올라오는 애니메이션을 만든다.
  ///
  /// - Parameters:
  ///   - presented: 표시될 시트다.
  ///   - presenting: 시트를 표시하는 화면이다.
  ///   - source: 표시를 요청한 화면이다.
  /// - Returns: 시트 표시 애니메이션이다.
  func animationController(
    forPresented presented: UIViewController,
    presenting: UIViewController,
    source: UIViewController
  ) -> UIViewControllerAnimatedTransitioning? {
    BottomSheetAnimator(isPresenting: true)
  }

  /// 시트가 화면 아래로 사라지는 애니메이션을 만든다.
  ///
  /// - Parameter dismissed: 닫을 시트다.
  /// - Returns: 시트 닫기 애니메이션이다.
  func animationController(
    forDismissed dismissed: UIViewController
  ) -> UIViewControllerAnimatedTransitioning? {
    BottomSheetAnimator(isPresenting: false)
  }
}

/// 시트 외부의 탭을 지도에 전달하고 큰 높이에서만 배경을 가린다.
fileprivate final class BottomSheetPresentationController: UIPresentationController {
  /// 높이 전환에 필요한 드래그 거리(포인트)이다.
  private static let dragThreshold: CGFloat = 36

  /// 시트 높이와 닫기 동작을 보관한다.
  private let sheet: BottomSheetTransition
  /// 펼쳤을 때 지도 조작을 막는 어두운 배경이다.
  private let dimmingView = UIView()
  /// 시트의 둥근 모서리에 잘리지 않도록 바깥에 그릴 상단 그림자다.
  private let shadowView = UIView()
  /// 탭 또는 드래그로 높이를 바꾸는 손잡이다.
  private let grabber = UIButton(type: .custom)
  /// 전환이 끝난 뒤에만 배경 화면이 터치를 받을 수 있다.
  private var allowsBackgroundTouches = false

  /// 시트 콘텐츠와 이를 표시하는 화면을 연결한다.
  ///
  /// - Parameters:
  ///   - presentedViewController: 시트 콘텐츠 화면이다.
  ///   - presenting: 시트를 표시하는 화면이다.
  ///   - sheet: 시트 높이와 닫기 동작을 보관하는 전환 객체다.
  init(
    presentedViewController: UIViewController,
    presenting: UIViewController?,
    sheet: BottomSheetTransition
  ) {
    self.sheet = sheet
    super.init(presentedViewController: presentedViewController, presenting: presenting)
  }

  /// 지도 뷰를 시트가 열린 동안 유지한다.
  override var shouldRemovePresentersView: Bool { false }

  /// 콘텐츠 뷰를 화면 좌우와 아래에 맞춘 프레임이다.
  override var frameOfPresentedViewInContainerView: CGRect {
    guard let container = self.containerView else { return .zero }

    /// 선택한 높이에서 차지하는 콘텐츠 높이(포인트)다.
    let height = self.sheet.height == .large
      ? BottomSheetTransition.maximumHeight(in: container)
      : BottomSheetTransition.mediumHeight(in: container)

    return CGRect(
      x: container.bounds.minX,
      y: container.bounds.maxY - height,
      width: container.bounds.width,
      height: height
    )
  }

  /// 시트의 배경과 높이 조절 손잡이를 연결한다.
  override func presentationTransitionWillBegin() {
    guard let container = self.containerView, let panel = self.presentedView else { return }

    panel.layer.cornerRadius = BottomSheetTransition.cornerRadius
    panel.layer.maskedCorners = [.layerMinXMinYCorner, .layerMaxXMinYCorner]
    panel.clipsToBounds = true
    panel.applyRoutusBorder(lightShadow: nil)

    self.dimmingView.backgroundColor = UIColor.black.withAlphaComponent(0.24)
    self.dimmingView.translatesAutoresizingMaskIntoConstraints = false
    container.insertSubview(self.dimmingView, at: 0)
    NSLayoutConstraint.activate([
      self.dimmingView.leadingAnchor.constraint(equalTo: container.leadingAnchor),
      self.dimmingView.trailingAnchor.constraint(equalTo: container.trailingAnchor),
      self.dimmingView.topAnchor.constraint(equalTo: container.topAnchor),
      self.dimmingView.bottomAnchor.constraint(equalTo: container.bottomAnchor),
    ])

    self.shadowView.isUserInteractionEnabled = false
    self.shadowView.layer.cornerRadius = BottomSheetTransition.cornerRadius
    self.shadowView.layer.shadowRadius = 14
    self.shadowView.layer.shadowOffset = CGSize(width: 0, height: -5)
    self.shadowView.layer.shadowOpacity = 0.2
    self.shadowView.backgroundColor = UIColor { traits in
      traits.userInterfaceStyle == .dark ? .routusBackground : .clear
    }
    container.insertSubview(self.shadowView, aboveSubview: self.dimmingView)
    self.shadowView.isHidden = true
    self.installGrabber(in: panel)
    self.updateDimming()
  }

  /// 시트 표시가 끝난 뒤 바깥 터치를 받을 창을 연결한다.
  ///
  /// - Parameter completed: 표시 전환을 완료했으면 참이다.
  override func presentationTransitionDidEnd(_ completed: Bool) {
    guard completed, let window = self.containerView?.window as? BottomSheetWindow else { return }

    self.allowsBackgroundTouches = true
    self.shadowView.frame = self.frameOfPresentedViewInContainerView
    self.shadowView.isHidden = false
    window.activeSheet = self
  }

  /// 회전이나 크기 변화 후에도 시트를 화면의 세 가장자리에 붙인다.
  override func containerViewDidLayoutSubviews() {
    super.containerViewDidLayoutSubviews()
    guard self.presentedView?.transform.isIdentity == true else { return }

    self.presentedView?.frame = self.frameOfPresentedViewInContainerView
    self.shadowView.frame = self.frameOfPresentedViewInContainerView
  }

  /// 시트가 닫힐 때 어두운 배경도 함께 사라지게 한다.
  override func dismissalTransitionWillBegin() {
    self.allowsBackgroundTouches = false
    self.presentedViewController.transitionCoordinator?.animate(alongsideTransition: { _ in
      self.shadowView.alpha = 0
      self.dimmingView.alpha = 0
    })
  }

  /// 전환이 완료되면 표시용 뷰를 제거하고 취소되면 배경을 복원한다.
  ///
  /// - Parameter completed: 시트 닫기가 끝났으면 참이다.
  override func dismissalTransitionDidEnd(_ completed: Bool) {
    if completed {
      self.shadowView.removeFromSuperview()
      self.grabber.removeFromSuperview()
      self.dimmingView.removeFromSuperview()
    } else {
      self.shadowView.alpha = 1
      self.allowsBackgroundTouches = true
      self.updateDimming()
    }
  }

  /// 중간 높이에서 시트 위의 지도나 검색창이 터치를 받도록 한다.
  ///
  /// - Parameters:
  ///   - point: 창 좌표계의 터치 위치다.
  ///   - window: 시트가 표시된 앱 창이다.
  ///   - event: UIKit 터치 이벤트다.
  /// - Returns: 배경 화면의 터치 대상이다. 시트가 처리해야 하면 nil이다.
  func backgroundHit(at point: CGPoint, in window: UIWindow, event: UIEvent?) -> UIView? {
    guard
      self.allowsBackgroundTouches,
      self.sheet.height == .medium,
      self.presentedViewController.presentedViewController == nil,
      let panel = self.presentedView,
      panel.window === window,
      panel.frame.minY > 0,
      panel.convert(point, from: window).y < 0,
      let background = self.presentingViewController.viewIfLoaded
    else {
      return nil
    }

    return background.hitTest(background.convert(point, from: window), with: event)
  }

  /// 손잡이를 추가하고 탭 및 드래그를 연결한다.
  ///
  /// - Parameter panel: 시트 콘텐츠를 담는 뷰다.
  private func installGrabber(in panel: UIView) {
    /// 시트 상단에 표시하는 손잡이 막대다.
    let bar = UIView()
    bar.backgroundColor = .tertiaryLabel
    bar.layer.cornerRadius = 2.5
    bar.isUserInteractionEnabled = false
    bar.translatesAutoresizingMaskIntoConstraints = false
    self.grabber.translatesAutoresizingMaskIntoConstraints = false
    self.grabber.addSubview(bar)
    panel.addSubview(self.grabber)
    NSLayoutConstraint.activate([
      self.grabber.topAnchor.constraint(equalTo: panel.topAnchor),
      self.grabber.centerXAnchor.constraint(equalTo: panel.centerXAnchor),
      self.grabber.widthAnchor.constraint(equalToConstant: 96),
      self.grabber.heightAnchor.constraint(equalToConstant: 24),
      bar.centerXAnchor.constraint(equalTo: self.grabber.centerXAnchor),
      bar.topAnchor.constraint(equalTo: self.grabber.topAnchor, constant: 7),
      bar.widthAnchor.constraint(equalToConstant: 36),
      bar.heightAnchor.constraint(equalToConstant: 5),
    ])
    self.grabber.addTarget(self, action: #selector(self.toggleHeight), for: .touchUpInside)
    self.grabber.addGestureRecognizer(
      UIPanGestureRecognizer(target: self, action: #selector(self.dragGrabber(_:)))
    )
  }

  /// 중간 높이와 큰 높이 사이를 전환한다.
  @objc private func toggleHeight() {
    self.resize(to: self.sheet.height == .large ? .medium : .large)
  }

  /// 손잡이 드래그로 시트 높이를 바꾸거나 중간 높이에서 닫는다.
  ///
  /// - Parameter gesture: 손잡이의 세로 이동을 전달하는 제스처다.
  @objc private func dragGrabber(_ gesture: UIPanGestureRecognizer) {
    /// 손잡이의 시작 위치부터 아래쪽으로 이동한 거리(포인트)다.
    let movement = gesture.translation(in: self.containerView).y
    switch gesture.state {
    case .changed:
      guard let container = self.containerView else { return }

      /// 현재 높이 단계에서의 시트 프레임이다.
      let frame = self.frameOfPresentedViewInContainerView

      /// 사용자가 드래그 중인 시트의 높이(포인트)다.
      let height = min(
        BottomSheetTransition.maximumHeight(in: container),
        max(150, frame.height - movement)
      )

      self.presentedView?.frame = CGRect(
        x: frame.minX,
        y: frame.maxY - height,
        width: frame.width,
        height: height
      )
      self.shadowView.frame = self.presentedView?.frame ?? frame
    case .ended:
      if movement < -Self.dragThreshold {
        self.resize(to: .large)
      } else if movement > Self.dragThreshold, self.sheet.height == .medium {
        self.sheet.onClose?()
      } else {
        self.resize(to: movement > Self.dragThreshold ? .medium : self.sheet.height)
      }
    case .cancelled, .failed:
      self.resize(to: self.sheet.height)
    default:
      break
    }
  }

  /// 새 높이로 시트를 움직이고 배경의 터치 상태를 갱신한다.
  ///
  /// - Parameter height: 시트가 도착할 높이다.
  private func resize(to height: BottomSheetTransition.Height) {
    self.sheet.setHeight(height)
    UIView.animate(withDuration: 0.25, delay: 0, options: [.beginFromCurrentState]) {
      self.presentedView?.frame = self.frameOfPresentedViewInContainerView
      self.shadowView.frame = self.frameOfPresentedViewInContainerView
      self.updateDimming()
    }
  }

  /// 큰 높이에서만 배경을 어둡게 하고 지도 조작을 막는다.
  private func updateDimming() {
    /// 배경의 지도 조작을 막을지 나타낸다.
    let expanded = self.sheet.height == .large
    self.dimmingView.alpha = expanded ? 1 : 0
    self.dimmingView.isUserInteractionEnabled = expanded
    self.presentedView?.accessibilityViewIsModal = expanded
    self.grabber.accessibilityLabel = expanded ? "결과 시트 접기" : "결과 시트 펼치기"
  }
}

/// 표시와 닫기에서 시트를 화면 아래로 이동시킨다.
private final class BottomSheetAnimator: NSObject {
  /// 표시 애니메이션이면 참이다.
  let isPresenting: Bool

  /// 시트 이동 방향을 정한다.
  ///
  /// - Parameter isPresenting: 시트를 표시하면 참이다.
  init(isPresenting: Bool) {
    self.isPresenting = isPresenting
  }
}

/// UIKit의 표시와 닫기 수명주기에 애니메이션을 연결한다.
extension BottomSheetAnimator: UIViewControllerAnimatedTransitioning {
  /// 시트 전환에 사용할 시간을 반환한다.
  ///
  /// - Parameter transitionContext: UIKit이 제공하는 전환 정보다.
  /// - Returns: 전환 소요 시간(초)이다.
  func transitionDuration(
    using transitionContext: UIViewControllerContextTransitioning?
  ) -> TimeInterval {
    UIAccessibility.isReduceMotionEnabled ? 0 : 0.25
  }

  /// 화면 하단에서 시트를 올리거나 내린다.
  ///
  /// - Parameter transitionContext: 시트와 컨테이너를 전달하는 전환 정보다.
  func animateTransition(using transitionContext: UIViewControllerContextTransitioning) {
    guard
      let panel = transitionContext.view(forKey: self.isPresenting ? .to : .from)
    else {
      transitionContext.completeTransition(false)
      return
    }

    if self.isPresenting, let controller = transitionContext.viewController(forKey: .to) {
      panel.frame = transitionContext.finalFrame(for: controller)
      transitionContext.containerView.addSubview(panel)
      panel.transform = CGAffineTransform(translationX: 0, y: panel.bounds.height)
    }
    UIView.animate(
      withDuration: self.transitionDuration(using: transitionContext),
      delay: 0,
      options: .curveEaseInOut
    ) {
      panel.transform = self.isPresenting
        ? .identity
        : CGAffineTransform(translationX: 0, y: panel.bounds.height)
    } completion: { _ in
      /// UIKit이 전환을 완료했는지 나타낸다.
      let completed = !transitionContext.transitionWasCancelled
      transitionContext.completeTransition(completed)
      panel.transform = .identity
    }
  }
}
