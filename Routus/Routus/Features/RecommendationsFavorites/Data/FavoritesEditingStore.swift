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
  /// 화면의 하트 표시 기준에 맞는 저장 항목을 확인한다.
  ///
  /// - Parameters:
  ///   - place: 추천 결과나 일반 상세에서 표시하는 장소.
  ///   - placeOnly: 저장한 곳에서 추천받은 경우 활동명과 무관하게 장소만 비교한다.
  /// - Returns: 현재 화면에 표시할 즐겨찾기 상태.
  /// - Throws: 저장 목록을 불러오지 못하면 발생한다.
  func isFavorite(_ place: Place, placeOnly: Bool = false) throws -> Bool {
    try self.loadFavorites().contains { $0.includes(place, placeOnly: placeOnly) }
  }

  /// 표시된 하트와 같은 기준으로 해제하거나 최신 추천 활동을 저장한다.
  ///
  /// - Parameters:
  ///   - place: 화면에 표시하거나 저장할 장소.
  ///   - placeOnly: 저장한 곳에서 추천받은 경우 활동명과 무관하게 장소만 비교한다.
  /// - Returns: 저장 후에는 참, 삭제 후에는 거짓.
  /// - Throws: 기존 상태를 조회하거나 저장 또는 삭제하지 못하면 발생한다.
  @discardableResult
  func toggleFavorite(_ place: Place, placeOnly: Bool = false) throws -> Bool {
    if try self.isFavorite(place, placeOnly: placeOnly) {
      try self.delete(placeIDs: [place.id])
      return false
    }
    try self.save(place, recommendation: place.recommendation)
    return true
  }
}

/// 저장한 장소가 추천 활동까지 포함하는지 판단한다.
extension FavoritePlace {
  /// 일반 검색과 저장 장소 추천은 장소만 비교하고 일반 추천은 활동까지 비교한다.
  ///
  /// 활동 ID가 없는 기존 모델에서는 추천 이유와 예상 시간이 바뀌어도 활동명이 같으면 같은 활동이다.
  ///
  /// - Parameters:
  ///   - candidate: 일반 화면 또는 추천에서 표시할 장소.
  ///   - placeOnly: 저장한 곳에서 추천받은 경우 활동명과 무관하게 장소만 비교한다.
  /// - Returns: 현재 화면에서 저장된 항목으로 표시할 때 참이다.
  func includes(_ candidate: Place, placeOnly: Bool = false) -> Bool {
    guard
      self.place.id == candidate.id
    else {
      return false
    }
    guard
      !placeOnly,
      let activity = candidate.recommendation
    else {
      return true
    }

    return self.recommendation?.activityName == activity.activityName
  }
}
