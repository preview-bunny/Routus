import Foundation

/// 지도에서 실제 추천 조건을 전달하는 경로를 검증한다.
extension Checks {
  /// 위치 확인 및 지역 전환에 시간이 걸려도 범위와 마감은 유지한다.
  ///
  /// - Throws: 지도 검색 서비스에 전달한 요청이 다르면 실패한다.
  static func checkActivitySubmission() async throws {
    /// 기준점 확인보다 앞선 최초 제출 시각이다.
    let now = Date()
    /// 실제 입력 화면의 분 단위 계약으로 조건을 제출한다.
    var editor = QuickSearchConditionsViewModel(supportsMinutePreferences: true)
    editor.apply("45", isTime: true)
    editor.apply("8000", isTime: false)
    editor.toggleActivity(.rest)
    editor.setIndoorPreference(true)
    guard let criteria = editor.submit(), let input = ActivitySearchInput.submitted(
      criteria: criteria,
      includedIDs: ["b", "a", "a"],
      at: now
    ) else { throw Failure(description: "분 단위 조건 제출 실패") }
    /// 빈 저장 목록은 전체 검색으로 바뀌지 않는다.
    let empty = ActivitySearchInput.submitted(criteria: criteria, includedIDs: [])
    try check(empty == nil, "빈 저장 범위로 요청 생성")
    /// 지도에서 발송한 요청을 순서대로 기록한다.
    let service = Search()
    /// 실제 네트워크와 위치 센서를 사용하지 않는 지도 모델이다.
    let map = MainMapViewModel(
      placeSearchService: service,
      walkingRouteService: Routes(),
      tracker: Tracker()
    )
    map.submitActivitySearch(input, center: self.start, at: now.addingTimeInterval(10))
    try await self.wait("최초 검색 누락") { service.count == 1 }
    guard let next = map.currentActivitySearch else { throw Failure(description: "조건 유실") }
    map.resetPlaceSearch()
    /// 새 지역을 선택했다가 다시 현재 위치로 돌아온다.
    let region = SearchRegion(id: "end", name: "강남", center: self.end, subtitle: nil)
    map.selectRegion(region, resuming: next)
    try await self.wait("지역 변경 조회 누락") { service.count == 2 }
    map.returnToUserLocation(at: self.start)
    try await self.wait("내 위치 복귀 누락") { service.count == 3 }
    /// 도착한 순서대로 각 요청의 검색 중심을 확인한다.
    let centers = service.requests.map(\.center)
    try check(centers == [self.start, self.end, self.start], "기준점 불일치")
    for request in service.requests {
      guard case let .conditions(_, nil, filters, value?) = request else {
        throw Failure(description: "추천 요청 형식 오류")
      }
      try check(value.availableMinutes == 45 && value.availableTime == nil, "시간 구간 사용")
      try check(value.deadline == now.addingTimeInterval(2700), "마감 연장")
      try check(value.includedPlaceIDs == ["a", "b"], "저장 범위 변경")
      try check(value.preferIndoor == true && value.activityTypes == ["rest"], "조건 유실")
      try check(filters.maxBudgetKRWPerPerson == 8000, "예산 유실")
      try check(filters.maxDistanceMeters == 500, "기본 반경 유실")
    }
    map.submitSearch(.nearby(center: self.start))
    try check(map.currentActivitySearch == nil, "주변 검색에 이전 추천이 남음")
  }

  /// 실패 재시도는 동의를 다시 읽고 마감 이후에는 입력으로 돌려보낸다.
  ///
  /// - Throws: 기한이 연장되거나 이전 취향을 재전송하면 실패한다.
  static func checkActivityRetry() async throws {
    /// 매번 도보 조회 실패를 돌려주는 공통 사례다.
    let map = MainMapViewModel(
      placeSearchService: try SamplePlaceSearchService(caseID: "walkingError"),
      walkingRouteService: Routes(),
      tracker: Tracker()
    )
    /// 전체 장소를 대상으로 하는 기본 검색의 최초 시각이다.
    let now = Date()
    guard let input = ActivitySearchInput.submitted(
      criteria: RecommendationCriteria(),
      includedIDs: nil,
      at: now
    ) else { throw Failure(description: "기본 검색 누락") }
    map.preferredTypes = { _ in ["walk"] }
    map.submitActivitySearch(input, center: self.start, at: now)
    try await self.wait("도보 오류 누락") {
      map.statusBanner == .walkingRouteUnavailable(hasPreviousResults: false)
    }
    guard case let .conditions(_, _, _, first?) = map.lastRequest else {
      throw Failure(description: "조건 누락")
    }
    try check(first.includedPlaceIDs == nil && first.preferredActivityTypes == ["walk"], "취향")
    map.preferredTypes = { _ in nil }
    map.retrySearch(at: now.addingTimeInterval(30))
    guard case let .conditions(_, _, _, retry?) = map.lastRequest else {
      throw Failure(description: "재시도 누락")
    }
    try check(first.deadline == retry.deadline && retry.preferredActivityTypes == nil, "동의 철회")
    try await self.wait("재시도 미완료") {
      map.statusBanner == .walkingRouteUnavailable(hasPreviousResults: false)
    }
    /// 만료 시 조건 입력으로 돌아가는지 확인한다.
    var expired = false
    map.onActivitySearchExpired = { _ in expired = true }
    map.retrySearch(at: input.deadline)
    try check(expired, "마감 이후 재시도 허용")
  }
}
