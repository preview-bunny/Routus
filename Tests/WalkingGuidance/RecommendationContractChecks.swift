import Foundation

/// 공통 응답과 즐겨찾기 저장 형식의 호환성을 검사한다.
extension Checks {
  /// 고정 응답을 재생할 조건 검색 요청이다.
  private static var sampleRequest: PlaceSearchRequest {
    .conditions(center: self.start, keyword: nil, filters: .init())
  }

  /// 성공 7종과 실패 3종을 실제 검색 서비스와 동일한 방식으로 읽는다.
  ///
  /// - Throws: 표시할 활동이나 상태, 시각, 오류 구분이 다르면 실패한다.
  static func checkRecommendationCases() async throws {
    /// 사례별 결과 수, AI 대체 여부, 도보 평가 미완료 여부다.
    let cases = [
      ("saved", 1, false, false), ("ten", 10, false, false),
      ("empty", 0, false, false), ("fallback", 1, true, false),
      ("partial", 1, false, true), ("incomplete", 0, false, true),
      ("partialFallback", 1, true, true)
    ]

    for (id, count, unavailable, incomplete) in cases {
      /// 앱 리소스에서 고정 응답을 읽은 서비스다.
      let service = try SamplePlaceSearchService(caseID: id)

      /// 독립적인 두 상태와 서버 순서를 확인할 결과다.
      let response = try await service.search(self.sampleRequest)

      try check(response.places.count == count, id)
      try check(response.detailContext == nil, "이전 목록에 상세 정보가 생김")
      try check(response.recommendationUnavailable == unavailable, id)
      try check(response.walkingEvaluationIncomplete == incomplete, id)
      try check(service.clock == ISO8601DateFormatter().date(from: "2026-12-22T05:00:00Z"), id)
      for (index, place) in response.places.enumerated() {
        /// 응답에 있는 원래 추천 순위와 계산 시각을 비교한다.
        let activity = place.recommendation
        try check(activity?.rank == index + 1, id)
        try check(activity?.calculatedAt == service.clock, id)
        try check((activity?.reason == nil) == unavailable, id)
      }
    }
    for id in ["walkingError", "invalid", "dataError"] {
      do {
        _ = try await SamplePlaceSearchService(caseID: id).search(self.sampleRequest)

        throw Failure(description: "오류 응답을 성공으로 처리함: \(id)")
      } catch let error as PlaceSearchError {
        switch (id, error) {
        case ("walkingError", .walkingRouteUnavailable), ("invalid", .invalidRequest),
            ("dataError", .placeDataUnavailable):
          break
        default:
          throw error
        }
      }
    }
  }

  /// 신규 검색의 누락된 값과 잘못된 초 단위 합계를 거른다.
  ///
  /// - Throws: 불완전한 추천을 정상으로 읽거나 유효한 응답을 거부하면 실패한다.
  static func checkRecommendationValidation() throws {
    /// 공통 사례와 같은 시간 단위를 쓰는 원본 추천이다.
    let body = """
      {"places":[{"id":"a","name":"카페","category":"카페","latitude":37,"longitude":127,
      "recommendation":{"activityID":"a:rest:0","activityName":"휴식","activityType":"rest",
      "rank":1,"reason":"조용해요.","walkingDurationSeconds":300,"estimatedDurationSeconds":1200,
      "totalDurationSeconds":1500,"calculatedAt":"2026-12-22T05:00:00Z","hoursVerified":false,
      "latestArrivalAt":"2026-12-22T05:10:00Z"}}]}
      """

    _ = try PlaceSearchResponse.decode(status: 200, data: Data(body.utf8), requiresActivity: true)
    for invalid in [
      body.replacingOccurrences(of: "1500", with: "1499"),
      body.replacingOccurrences(of: "activityID", with: "unknown"),
      body.replacingOccurrences(of: "조용해요.", with: " ")
    ] {
      do {
        _ = try PlaceSearchResponse.decode(
          status: 200,
          data: Data(invalid.utf8),
          requiresActivity: true
        )
        throw Failure(description: "잘못된 추천을 허용함")
      } catch PlaceSearchError.invalidRecommendation {}
    }
  }

  /// 구형 장소와 이유 없는 신규 추천을 임시 저장소에 저장한 뒤 다시 연다.
  ///
  /// - Throws: 이전 형식 해석 또는 저장 전후 값 비교가 실패하면 발생한다.
  static func checkRecommendationStorage() async throws {
    /// 신규 추천 속성이 없는 이전 즐겨찾기 JSON이다.
    let oldJSON = """
      {"id":"old","name":"책방","category":"서점","coordinate":{"latitude":37,"longitude":127},
      "recommendation":{"activityName":"독서","reason":"책을 읽어요.","estimatedDurationSeconds":600}}
      """

    /// 기존 저장 장소에는 새 활동 ID와 시간이 없어야 한다.
    let old = try JSONDecoder().decode(Place.self, from: Data(oldJSON.utf8))
    try check(old.recommendation?.reason == "책을 읽어요.", "이전 이유 복원")
    try check(old.recommendation?.activityID == nil, "이전 활동 ID")
    /// 새 조건 기준 추천에는 이유가 없어도 활동과 비용이 있어야 한다.
    let service = try SamplePlaceSearchService(caseID: "fallback")
    /// 실제 검색 응답에서 저장할 첫 장소를 가져온다.
    guard
      let place = try await service.search(self.sampleRequest).places.first
    else {
      throw Failure(description: "조건 기준 추천 누락")
    }

    try check(place.recommendation?.totalDurationSeconds == 1500, "총시간")
    try check(place.recommendation?.estimatedCostKRWPerPerson == 4500, "1인 비용")

    /// 검사 전용 임시 경로에만 저장한다.
    let directory = FileManager.default.temporaryDirectory
      .appendingPathComponent(UUID().uuidString)

    defer {
      // 임시 파일 정리 실패가 검사 결과를 덮어쓰지 않게 한다.
      try? FileManager.default.removeItem(at: directory)
    }
    /// 두 저장소 인스턴스가 공유할 임시 파일이다.
    let url = directory.appendingPathComponent("favorites.sqlite")
    /// 저장한 항목을 별도 인스턴스에서 다시 읽는다.
    let store = try CoreDataFavoritesStore(storeURL: url)
    for candidate in [old, place] {
      try store.save(candidate, recommendation: candidate.recommendation)
    }
    /// 장소와 추천이 별도 속성으로 저장된 결과다.
    let restored = try CoreDataFavoritesStore(storeURL: url).loadFavorites()
    for candidate in [old, place] {
      /// 장소와 별도로 저장한 추천도 같은 값이어야 한다.
      let expected = FavoritePlace(place: candidate, recommendation: candidate.recommendation)
      try check(restored.contains(expected), candidate.id)
    }
  }
}
