import UIKit

/// 시작 화면을 표시하고 장소 검색 세그웨이의 준비를 전달한다.
final class ViewController: UIViewController {
  /// 장소 검색을 열고 마지막으로 제출한 검색어를 표시하는 버튼이다.
  @IBOutlet private weak var searchButton: UIButton!

  /// 장소 검색 화면의 입력 데이터와 제출·취소 후 복귀를 관리한다.
  private let placeSearchCoordinator = PlaceSearchCoordinator()

  /// 스토리보드의 검색 세그웨이가 열 대상 화면을 코디네이터에 전달한다.
  ///
  /// - Parameters:
  ///   - segue: 스토리보드에서 실행할 전환이다.
  ///   - sender: 전환을 시작한 요소다.
  override func prepare(for segue: UIStoryboardSegue, sender: Any?) {
    super.prepare(for: segue, sender: sender)
    guard segue.identifier == "ShowPlaceSearch" else { return }

    /// 스토리보드 레퍼런스로 불러온 장소 검색 화면이다.
    guard let search = segue.destination as? PlaceSearchViewController else { return }

    self.placeSearchCoordinator.prepare(search) { [weak self] keyword in
      self?.searchButton.setTitle(keyword, for: .normal)
    }
  }
}
