/// 즐겨찾기를 조회하고 저장하며 삭제하는 저장소다.
@MainActor
protocol FavoritesEditingStore: FavoritesStore {
  /// 식별자가 일치하는 즐겨찾기를 삭제한다.
  ///
  /// - Parameter placeIDs: 삭제할 장소의 고유 식별자 집합.
  /// - Throws: 삭제할 레코드를 조회하거나 삭제 결과를 저장하지 못하면 발생한다.
  func delete(placeIDs: Set<String>) throws
}

/// 장소의 저장과 취소를 하나의 동작으로 제공한다.
extension FavoritesEditingStore {
  /// 현재 저장 여부를 확인해 장소를 추가하거나 삭제한다.
  ///
  /// - Parameter place: 화면에 표시하거나 저장할 장소.
  /// - Returns: 저장 후에는 참, 삭제 후에는 거짓.
  /// - Throws: 기존 상태를 조회하거나 저장 또는 삭제하지 못하면 발생한다.
  @discardableResult
  func toggleFavorite(_ place: Place) throws -> Bool {
    if try self.loadFavorites().contains(where: { $0.place.id == place.id }) {
      try self.delete(placeIDs: [place.id])
      return false
    }
    try self.save(place, recommendation: place.recommendation)
    return true
  }
}
