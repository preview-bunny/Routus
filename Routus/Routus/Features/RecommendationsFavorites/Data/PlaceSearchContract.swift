import Foundation

/// 즐겨찾기에 저장한 장소와 추천 활동을 묶는다.
struct FavoritePlace {
  /// 즐겨찾기에 저장한 장소다.
  let place: Place
  /// 장소와 함께 저장한 추천 활동이다.
  let recommendation: Recommendation?
}

/// 화면들이 공유하는 즐겨찾기 조회와 저장 동작을 정의한다.
@MainActor
protocol FavoritesStore {
  /// 저장한 즐겨찾기를 조회한다.
  ///
  /// - Returns: 저장한 장소와 추천 활동을 묶은 목록.
  /// - Throws: 저장소 조회 또는 장소와 활동의 복원에 실패하면 발생한다.
  func loadFavorites() throws -> [FavoritePlace]
  /// 장소와 선택한 추천 활동을 저장한다.
  ///
  /// - Parameters:
  ///   - place: 화면에 표시하거나 저장할 장소.
  ///   - recommendation: 장소에 연결된 추천 활동. 일반 장소에는 값이 없을 수 있다.
  /// - Throws: 장소나 활동을 인코딩하거나 저장소를 갱신하지 못하면 발생한다.
  func save(_ place: Place, recommendation: Recommendation?) throws
}
