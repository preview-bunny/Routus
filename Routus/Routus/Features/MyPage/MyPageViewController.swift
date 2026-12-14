import UIKit

/// 마이페이지 탭의 기본 화면. 하위 기능은 아직 구현 범위가 아니라 준비 중 안내만 보여준다.
final class MyPageViewController: UIViewController {
  /// 마이페이지 메뉴 제목 목록.
  private static let menuTitles = ["내 활동 기록", "AI 추천 설정", "계정 정보"]

  /// 내비게이션 바를 숨기고 마이페이지를 보여준다.
  ///
  /// - Parameter animated: 애니메이션을 적용할지 여부.
  override func viewWillAppear(_ animated: Bool) {
    super.viewWillAppear(animated)
    self.navigationController?.setNavigationBarHidden(true, animated: animated)
  }

    /// 마이페이지 메뉴 제목 목록.
  /// 누른 메뉴가 아직 준비 중임을 경고 창으로 알린다.
  ///
  /// - Parameter sender: 동작을 일으킨 버튼.
  @IBAction private func menuRowDidTap(_ sender: UIButton) {
    let titles = Self.menuTitles
    /// 누른 메뉴의 제목.
    let title = titles.indices.contains(sender.tag) ? titles[sender.tag] : "준비 중"
    /// 준비 중임을 알리는 경고 창.
    let alert = UIAlertController(
      title: title,
      message: "곧 만나볼 수 있도록 준비하고 있어요.",
      preferredStyle: .alert
    )
    alert.addAction(UIAlertAction(title: "확인", style: .default))
    self.present(alert, animated: true)
  }
}
