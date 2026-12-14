import UIKit

/// 마이페이지 탭의 기본 화면. 하위 기능은 아직 구현 범위가 아니라 준비 중 안내만 보여준다.
final class MyPageViewController: UIViewController {
  private static let menuTitles = ["내 활동 기록", "AI 추천 설정", "계정 정보"]

  override func viewWillAppear(_ animated: Bool) {
    super.viewWillAppear(animated)
    self.navigationController?.setNavigationBarHidden(true, animated: animated)
  }

  @IBAction private func menuRowDidTap(_ sender: UIButton) {
    let titles = Self.menuTitles
    let title = titles.indices.contains(sender.tag) ? titles[sender.tag] : "준비 중"
    let alert = UIAlertController(
      title: title,
      message: "곧 만나볼 수 있도록 준비하고 있어요.",
      preferredStyle: .alert
    )
    alert.addAction(UIAlertAction(title: "확인", style: .default))
    self.present(alert, animated: true)
  }
}
