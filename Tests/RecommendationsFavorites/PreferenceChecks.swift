import Foundation

/// 개인화에 사용하는 정보와 저장 장소 범위를 검증한다.
extension FavoritesChecks {
  /// 새 요청, 평가 수정, 동의 철회와 삭제 후 복원을 검사한다.
  ///
  /// - Parameter directory: 테스트 전용 파일을 저장할 폴더다.
  /// - Throws: 임시 파일 또는 즐겨찾기 읽기와 쓰기에 실패하면 발생한다.
  static func checkPreferences(in directory: URL) throws {
    /// 기존 형식의 파일은 취향 설정 없이도 복원한다.
    let url = directory.appendingPathComponent("preferences.json")
    try Data(#"{"history":[]}"#.utf8).write(to: url)
    /// 진행 중 활동과 완료 기록을 관리할 저장소다.
    let store = try FileActivityStore(fileURL: url)

    /// 실제 사용자와 분리한 즐겨찾기다.
    let favorites = try CoreDataFavoritesStore(
      storeURL: directory.appendingPathComponent("preferences.sqlite")
    )

    /// 시간과 예산의 기본값을 사용하는 요청이다.
    let criteria = RecommendationCriteria()
    /// 저장과 숨김에 사용할 장소다.
    let cafe = self.preferencePlace("cafe", type: "rest")
    /// 두 번째 저장 장소다.
    let park = self.preferencePlace("park", type: "walk")
    try self.checkFavoriteReturn(store: favorites, cafe: cafe, park: park)
    try favorites.save(cafe, recommendation: cafe.recommendation)
    try favorites.save(park, recommendation: park.recommendation)
    /// 필터를 적용해도 저장한 장소 전부가 대상이다.
    var model = FavoritesViewModel(store: favorites)
    try model.reload()
    model.selectCategory("카페")
    precondition(model.visibleFavorites.count == 1 && model.savedPlaceIDs == ["cafe", "park"])

    /// 저장소 쓰기를 마친 뒤의 기준 시각이다.
    let now = Date()
    /// 요청에서 사용하는 조건만 뽑는다.
    ///
    /// - Returns: 신규 형식의 추천 조건이다.
    /// - Throws: 즐겨찾기를 읽지 못하면 발생한다.
    func preferences() throws -> RecommendationPreferences {
      guard
        case let .conditions(_, _, _, value?) = try criteria.activityRequest(
          center: cafe.coordinate,
          deadline: now.addingTimeInterval(1800),
          includedIDs: model.savedPlaceIDs,
          store: store,
          favorites: favorites,
          at: now
        )
      else {
        fatalError("추천 요청 누락")
      }

      return value
    }

    try store.dismissRecommendation(cafe, at: now)
    /// 미동의 요청은 선택한 저장 장소 범위만 포함한다.
    var request = try preferences()
    precondition(request.preferredActivityTypes == nil)
    precondition(request.includedPlaceIDs == ["cafe", "park"])
    /// 미동의 시 빈 배열이나 원본 신호를 보내지 않는다.
    let encoded = try JSONEncoder().encode(request)
    /// 저장한 장소 ID와 시간 외 개인 정보가 없는지 확인한다.
    let keys = try JSONSerialization.jsonObject(with: encoded) as! [String: Any]
    precondition(
      Set(keys.keys) == ["availableMinutes", "deadline", "includedPlaceIDs", "preferIndoor"]
    )

    /// 빈 저장 목록에서 전체 검색으로 바뀌지 않아야 한다.
    let empty = try criteria.activityRequest(
      center: cafe.coordinate,
      deadline: now.addingTimeInterval(1800),
      includedIDs: [],
      store: store,
      favorites: favorites,
      at: now
    )

    precondition(empty == nil)
    precondition(request.availableTime == nil && request.availableMinutes == 30)
    try store.setPreferencesEnabled(true)
    request = try preferences()
    precondition(Set(request.preferredActivityTypes ?? []) == ["walk", "rest"])
    /// 활동을 바꾸면 이전 유형의 가점이 사라진다.
    let changed = self.preferencePlace("park", type: "culture")
    try favorites.save(changed, recommendation: changed.recommendation)
    /// 새 활동을 저장한 다음의 계산 결과다.
    let updated = try store.preferredTypes(from: favorites, at: Date())
    precondition(Set(updated ?? []) == ["culture", "rest"])
    try favorites.delete(placeIDs: ["park"])
    /// 같은 활동을 두 번 숨겨도 한 번만 감점한다.
    let visit = self.execution()
    try store.replace(visit, replacing: nil)
    try store.complete(ActivityCompletion(
      executionID: visit.executionID,
      completedAt: now,
      actualMinutes: 15,
      actualCostKRW: 500,
      rating: .good
    )!)
    try store.dismissRecommendation(cafe, at: now)
    try store.dismissRecommendation(cafe, at: now)
    request = try preferences()
    precondition(request.preferredActivityTypes == ["rest"])
    try store.updateRating(.normal, executionID: visit.executionID)
    request = try preferences()
    precondition(request.preferredActivityTypes == nil)
    try store.updateRating(.good, executionID: visit.executionID)
    store.pendingActivity = .walk
    try store.setPreferencesEnabled(false)
    request = try preferences()
    precondition(store.pendingActivity == nil && request.preferredActivityTypes == nil)
    try store.setPreferencesEnabled(true)
    /// 삭제에서 제외할 진행 중 활동과 예약이다.
    let active = self.execution()
    try store.replace(active, replacing: nil)
    /// 활동 기록 삭제 전의 즐겨찾기와 활동을 모두 비교한다.
    let beforeDeletion = try favorites.loadFavorites()
    try store.clearHistory()
    /// 재저장하기 전에 즐겨찾기가 삭제되지 않았는지 확인한다.
    let afterDeletion = try favorites.loadFavorites()
    precondition(beforeDeletion.count == 1 && afterDeletion == beforeDeletion)
    /// 재실행 시에도 완료 기록만 사라지고 예약과 즐겨찾기는 남는다.
    let reopened = try FileActivityStore(fileURL: url)
    precondition(!reopened.usesPreferences && reopened.records().isEmpty)
    precondition(reopened.activeExecution() == active)
    try reopened.setPreferencesEnabled(true)
    try favorites.save(cafe, recommendation: nil)
    /// 일반 재저장은 삭제 전 가점을 복구하지 않는다.
    let after = try reopened.preferredTypes(from: favorites, at: Date())
    precondition(after == nil)
    try favorites.save(cafe, recommendation: cafe.recommendation)
    /// 삭제 후 다시 저장한 활동은 이전 감점 없이 계산한다.
    let fresh = try reopened.preferredTypes(from: favorites, at: Date())
    precondition(fresh == ["rest"])
    /// 동점과 90일 경계를 같은 시각으로 검증한다.
    var settings = ActivityPreferences()
    settings.enabled = true

    /// 기간 밖과 허용하지 않는 활동 유형은 제외한다.
    let ranked = settings.rankedTypes(
      history: [],
      saved: [
        ("solo", now), ("food", now), ("walk", now.addingTimeInterval(-1)),
        ("date", now.addingTimeInterval(-90 * 86400 - 1)), ("other", now)
      ],
      at: now
    )

    precondition(ranked == ["food", "solo"])

    /// 90일을 넘은 신호와 미래 신호는 점수를 만들지 않는다.
    let expired = settings.rankedTypes(
      history: [],
      saved: [
        ("walk", now.addingTimeInterval(-90 * 86400 - 1)), ("food", now.addingTimeInterval(1))
      ],
      at: now
    )

    precondition(expired == nil)
    print("동의·저장 범위·평가 갱신·중복 감점·삭제 후 재동의 검사 통과")
  }

  /// 상세에서 저장을 해제한 뒤 목록 복귀 시 필터와 추천 범위를 확인한다.
  ///
  /// - Parameters:
  ///   - store: 비어 있는 테스트 저장소다.
  ///   - cafe: 같은 분류에 남을 장소다.
  ///   - park: 다른 분류의 장소다.
  /// - Throws: 저장 또는 목록 갱신에 실패하면 오류를 전달한다.
  private static func checkFavoriteReturn(
    store: CoreDataFavoritesStore,
    cafe: Place,
    park: Place
  ) throws {
    /// 두 번째 카페를 추가해 같은 분류에 장소가 남는 경우를 만든다.
    let other = self.preferencePlace("second-cafe", type: "rest")
    for place in [cafe, other, park] {
      try store.save(place, recommendation: place.recommendation)
    }
    /// 목록과 상세가 같은 저장소를 사용한다.
    var list = FavoritesViewModel(store: store)
    try list.reload()
    list.selectCategory("카페")
    try store.delete(placeIDs: [other.id])
    try list.reload()
    precondition(list.category == "카페" && list.visibleFavorites.map(\.place.id) == [cafe.id])
    precondition(list.savedPlaceIDs == [cafe.id, park.id])
    try store.delete(placeIDs: [cafe.id])
    try list.reload()
    precondition(list.category == nil && list.visibleFavorites.map(\.place.id) == [park.id])
    try store.delete(placeIDs: [park.id])
    try list.reload()
    precondition(list.categories == [nil] && list.savedPlaceIDs.isEmpty && !list.canEdit)
    print("상세 해제 후 필터 유지·전체 복귀·빈 목록 검사 통과")
  }

  /// 지정한 유형의 추천 활동을 포함하는 장소를 만든다.
  ///
  /// - Parameters:
  ///   - id: 장소 식별자다.
  ///   - type: 서버에서 받은 활동 유형이다.
  /// - Returns: 저장할 장소다.
  private static func preferencePlace(_ id: String, type: String) -> Place {
    Place(
      id: id,
      name: id,
      category: id.hasSuffix("cafe") ? "카페" : "공원",
      coordinate: SamplePlaceSearchService.center,
      distanceMeters: 100,
      details: nil,
      recommendation: Recommendation(
        activityID: type,
        activityType: type,
        activityName: type,
        estimatedDurationSeconds: 600,
        estimatedCostKRWPerPerson: 0
      )
    )
  }
}
