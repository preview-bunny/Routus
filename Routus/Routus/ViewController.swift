import UIKit

/// 현재 시작 화면에서 장소 검색 화면으로 이동한다.
final class ViewController: UIViewController {
  /// 장소 검색을 열고 마지막으로 제출한 검색어를 표시하는 버튼이다.
  @IBOutlet private weak var searchButton: UIButton!

  /// 장소 검색에서 마지막으로 제출한 검색어다.
  private var submittedKeyword: String?

  /// 장소 검색 화면을 열고 검색어를 제출하면 시작 화면으로 복귀한다.
  ///
  /// - Parameter sender: 장소 검색을 여는 버튼이다.
  @IBAction private func openPlaceSearch(_ sender: UIButton) {
    /// 검색 화면을 시작 화면 위에 표시할 네비게이션 컨트롤러다.
    guard let navigationController = self.navigationController else { return }

    /// 장소 검색 화면의 레이아웃을 담고 있는 스토리보드다.
    let storyboard = UIStoryboard(name: "PlaceSearch", bundle: nil)
    /// 스토리보드에서 생성한 첫 화면이다.
    let initialController = storyboard.instantiateInitialViewController()
    /// 검색어를 전달하고 제출 결과를 받을 장소 검색 화면이다.
    guard let search = initialController as? PlaceSearchViewController else { return }

    search.configure(initialKeyword: self.submittedKeyword) { [weak self] keyword in
      /// 제출된 검색어를 표시할 시작 화면이다.
      guard let self else { return }

      self.submittedKeyword = keyword
      self.searchButton.setTitle(keyword, for: .normal)
      self.navigationController?.popViewController(animated: true)
    }
    search.hidesBottomBarWhenPushed = true
    navigationController.pushViewController(search, animated: true)
  }
}
