import UIKit

/// 장소 검색 세그웨이의 대상 화면을 설정하고 제출·취소 후 복귀를 처리한다.
final class PlaceSearchCoordinator {
  /// 검색 화면에 다시 들어갔을 때 채워 둘 마지막 제출 검색어다.
  private var submittedKeyword: String?

  /// 초기 검색어를 전달하고 검색이 끝났을 때의 동작을 연결한다.
  ///
  /// - Parameters:
  ///   - screen: 스토리보드가 열기 직전의 장소 검색 화면이다.
  ///   - onKeywordSubmitted: 유효한 검색어가 제출된 경우에 호출하는 동작이다.
  func prepare(
    _ screen: PlaceSearchViewController,
    onKeywordSubmitted: @escaping (String) -> Void
  ) {
    screen.hidesBottomBarWhenPushed = true
    screen.configure(initialKeyword: self.submittedKeyword) { [weak self, weak screen] keyword in
      /// 취소한 경우에는 전달되지 않는 제출 검색어다.
      if let keyword {
        self?.submittedKeyword = keyword
        onKeywordSubmitted(keyword)
      }

      screen?.navigationController?.popViewController(animated: true)
    }
  }
}
