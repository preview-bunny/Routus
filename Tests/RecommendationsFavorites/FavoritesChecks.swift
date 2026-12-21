import Foundation

/// 임시 저장소에서 장소와 최신 활동의 저장·교체·해제를 검증한다.
@main
enum FavoritesChecks {
  /// 같은 장소의 일반 검색 결과 또는 활동을 포함하는 추천 결과를 만든다.
  ///
  /// - Parameters:
  ///   - name: 일반 검색이면 생략할 활동명이다.
  ///   - reason: 같은 활동에 다른 이유가 붙는 경우를 확인할 문구다.
  /// - Returns: 같은 장소 ID를 가진 테스트 결과다.
  private static func place(_ name: String? = nil, reason: String = "실내") -> Place {
    Place(
      id: "test-cafe",
      name: "카페",
      category: "카페",
      coordinate: Coordinate(latitude: 37.54, longitude: 127.05),
      distanceMeters: 100,
      details: nil,
      recommendation: name.map { title in
        Recommendation(
          activityName: title,
          reason: reason,
          estimatedDurationSeconds: 1200,
          estimatedCostKRWPerPerson: 4500
        )
      }
    )
  }

  /// 앱 저장소와 격리된 데이터베이스를 사용해 저장 순서와 재실행 후 복원을 검사한다.
  ///
  /// - Throws: 임시 데이터베이스를 열거나 읽고 쓸 수 없을 때 발생한다.
  static func main() async throws {
    /// 테스트 실행 스크립트가 매번 새로 만든 디렉터리의 파일이다.
    let url = URL(fileURLWithPath: CommandLine.arguments[1]).appendingPathComponent("test.sqlite")
    /// 추천 활동이 없는 일반 검색 결과다.
    let plain = self.place()
    /// 처음 저장할 활동이다.
    let first = self.place("커피 마시기")
    /// 같은 장소에서 나중에 저장할 다른 활동이다.
    let latest = self.place("책 읽기")

    do {
      /// 일반 저장과 추천 하트 처리를 공유하는 저장소다.
      let store = try CoreDataFavoritesStore(storeURL: url)
      self.checkRecommendationDetail(store: store)
      try store.save(plain, recommendation: nil)
      /// 일반 장소가 있어도 아직 첫 활동은 저장되지 않았다.
      let alreadySaved = try store.isFavorite(first)
      precondition(!alreadySaved)

      /// 저장 장소 전용 추천은 일반 검색으로 저장한 경우에도 채운 하트다.
      let savedDetail = RecommendationDetailViewModel(
        place: first, store: store, isSavedPlaceSearch: true
      )

      /// 하트를 해제한 뒤에는 요청 ID에 남아 있어도 빈 하트로 표시한다.
      let filled = try savedDetail.isSaved()
      /// 상세 화면에서 즐겨찾기를 해제한 뒤의 저장 여부다.
      let removed = try savedDetail.toggleFavorite()
      /// 해제 후 저장소에서 다시 조회한 즐겨찾기 여부다.
      let empty = try savedDetail.isSaved()
      precondition(filled && !removed && !empty)
      try store.save(plain, recommendation: nil)
      /// 첫 추천을 누르면 같은 장소에 활동을 추가해야 한다.
      let added = try store.toggleFavorite(first)
      precondition(added)
      /// 다른 추천을 누르면 장소를 삭제하지 않고 활동을 바꿔야 한다.
      let replaced = try store.toggleFavorite(latest)
      precondition(replaced)
      try store.save(plain, recommendation: nil)
    }

    /// 저장소를 다시 연 뒤에도 일반 저장이 활동을 지우지 않았는지 확인한다.
    let reopened = try CoreDataFavoritesStore(storeURL: url)
    /// 같은 장소의 중복 레코드가 없어야 한다.
    let records = try reopened.loadFavorites()
    precondition(records == [FavoritePlace(place: plain, recommendation: latest.recommendation)])
    precondition(records[0].includes(plain))
    precondition(!records[0].includes(first))
    precondition(records[0].includes(first, placeOnly: true))
    precondition(records[0].includes(self.place("책 읽기", reason: "비 오는 날")))
    /// 같은 활동을 다시 누르면 저장이 해제되어야 한다.
    let stillSaved = try reopened.toggleFavorite(latest)
    /// 화면 상태와 실제 저장 결과를 대조한다.
    let remaining = try reopened.loadFavorites()
    precondition(!stillSaved && remaining.isEmpty)
    print("즐겨찾기 저장·활동 교체·재열기·해제 검사 통과")
    self.checkMonthlySummary()

    try await self.checkConditions()

    try self.checkActivityStore(in: url.deletingLastPathComponent())

    try await self.checkReview(in: url.deletingLastPathComponent())

    try self.checkHistory(in: url.deletingLastPathComponent())
    try self.checkPreferences(in: url.deletingLastPathComponent())

    try await self.checkDecision(in: url.deletingLastPathComponent())
  }
}
