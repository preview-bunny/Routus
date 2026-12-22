import UIKit

/// 스토리보드 화면에 상태와 외부 동작을 연결한다.
@MainActor
struct RecommendationFavoritesScreens {
  /// 추천 상세와 즐겨찾기가 공유하는 저장소다.
  let store: FavoritesEditingStore

  /// 이전 선택을 복원한 추천 조건 입력 화면을 준비한다.
  ///
  /// - Parameters:
  ///   - criteria: 적용할 추천 조건.
  ///   - onSubmit: 조건을 제출했을 때 실행할 동작.
  /// - Returns: 조건 입력 화면.
  func conditions(
    criteria: RecommendationCriteria,
    onSubmit: @escaping (RecommendationCriteria) -> Void
  ) -> QuickSearchConditionsViewController {
    /// 추천 조건 입력 장면이 있는 스토리보드다.
    let storyboard = UIStoryboard(name: "QuickSearchConditions", bundle: nil)

    /// 조건 상태와 제출 동작을 연결할 화면이다.
    let controller = storyboard.instantiateViewController(identifier: "QuickSearchConditions")
      as QuickSearchConditionsViewController

    // 미리보기는 서버를 거치지 않고 샘플 검색에 분 단위 조건을 그대로 전달한다.
    controller.viewModel = QuickSearchConditionsViewModel(
      criteria: criteria,
      supportsMinutePreferences: true
    )
    controller.onSubmit = onSubmit
    controller.hidesBottomBarWhenPushed = true
    return controller
  }

  /// 선택한 장소와 저장소를 연결한 추천 상세를 준비한다.
  ///
  /// - Parameters:
  ///   - place: 화면에 표시하거나 저장할 장소.
  ///   - previewRouteOrigin: 미리보기 도보 경로의 출발 좌표.
  /// - Returns: 추천 상세 화면.
  func recommendation(
    place: Place,
    previewRouteOrigin: Coordinate? = nil
  ) -> RecommendationDetailViewController {
    /// 추천 상세 장면이 있는 스토리보드다.
    let storyboard = UIStoryboard(name: "RecommendationDetail", bundle: nil)

    /// 추천 정보와 경로 미리보기 출발점을 연결할 화면이다.
    let controller = storyboard.instantiateViewController(identifier: "RecommendationDetail")
      as RecommendationDetailViewController

    controller.viewModel = RecommendationDetailViewModel(place: place, store: self.store)
    controller.previewRouteOrigin = previewRouteOrigin
    controller.hidesBottomBarWhenPushed = true
    return controller
  }
}
