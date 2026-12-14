import UIKit

/// AI 루트 탭의 기본 화면. 추천 기능은 아직 구현 범위가 아니라 준비 중 상태만 보여준다.
final class AIRouteViewController: UIViewController {
  override func viewWillAppear(_ animated: Bool) {
    super.viewWillAppear(animated)
    self.navigationController?.setNavigationBarHidden(true, animated: animated)
  }
}
