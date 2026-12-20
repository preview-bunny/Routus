import Foundation

/// 지도 검색과 상세 설명이 한 번의 검색 결과를 공유하는 환경이다.
@MainActor
final class DetailIntegrationFixture {
  /// 실제 지도 시계에 맞춘 도보와 활동 시간의 기준이다.
  let probe = DetailProbe(start: Date())
  /// 검색과 상세 호출 횟수를 독립적으로 검사한다.
  let search = Search()
  /// 실제 지도에서 사용하는 검색 상태와 복원 경로다.
  let map: MainMapViewModel
  /// 같은 검색을 취소하거나 다시 제출하는 데 사용한다.
  let input: ActivitySearchInput

  /// 상세 설명이 가능한 서버 대체 추천 네 곳을 준비한다.
  ///
  /// - Throws: 유효한 추천 입력을 만들 수 없으면 발생한다.
  init() throws {
    /// 분 단위 마감이 포함된 추천 입력이다.
    var criteria = RecommendationCriteria()
    criteria.time = .init(minutes: 30)
    guard let input = ActivitySearchInput.submitted(
      criteria: criteria, includedIDs: nil, at: self.probe.start
    ) else { throw Failure(description: "추천 입력 누락") }
    self.input = input
    self.map = MainMapViewModel(
      placeSearchService: self.search,
      walkingRouteService: Routes(),
      tracker: Tracker()
    )
    self.search.places = ["A", "B", "C", "D"].map(self.probe.place)
    self.search.recommendationUnavailable = true
    self.search.recommendationDetailService = self.probe
    self.search.detailContext = .init(summary: "first", signature: "test")
  }

  /// 지도에서 조건 검색을 제출하고 목록이 표시되기까지 기다린다.
  ///
  /// - Throws: 검색 결과가 표시되지 않으면 발생한다.
  func submit() async throws {
    self.map.submitActivitySearch(self.input, center: Checks.end, at: self.probe.start)
    try await Checks.wait("추천 결과 누락") { self.map.isResultsSheetVisible }
  }
}

/// 화면 전환과 분리된 검색 세션의 수명을 확인한다.
extension Checks {
  /// 검색 취소와 상세 복귀는 캐시를 유지하고 새 검색 성공과 검색 종료는 폐기한다.
  ///
  /// - Throws: 선택 전 통신하거나 검색 간에 설명이 섞이면 실패한다.
  static func checkMapDetailLifetime() async throws {
    /// 두 검색에서 같은 장소와 활동을 선택한다.
    let fixture = try DetailIntegrationFixture()
    /// 기존 지도에 적용한 마지막 검색 결과다.
    let map = fixture.map
    try await fixture.submit()
    guard let first = map.detailSession else { throw Failure(description: "세션 누락") }
    try check(fixture.probe.requests.isEmpty, "목록에서 미리 요청")
    first.open(fixture.probe.place("A"))
    try await self.wait("상세 누락") { first.state != .loading }
    guard case .loaded = first.state else { throw Failure(description: "대체 상세 실패") }
    first.close()
    map.prepareForDetailEntry()
    map.restoreAfterDetail()
    map.beginRecommendationWait(for: fixture.input)
    map.cancelRecommendationWait()
    try check(map.detailSession === first, "검색 취소로 이전 세션 유실")
    first.open(fixture.probe.place("A"))
    try check(fixture.probe.requests.count == 1, "복귀 시 재전송")
    fixture.search.detailContext = .init(summary: "next", signature: "test")
    try await fixture.submit()
    guard let next = map.detailSession, next !== first, first.state == .basic else {
      throw Failure(description: "새 검색에 이전 세션 유지")
    }
    next.open(fixture.probe.place("A"))
    try await self.wait("새 설명 누락") { next.state != .loading }
    try check(fixture.probe.requests.map { $0.detailContext.summary } == ["first", "next"],
              "새 검색에 이전 서명 사용")
    map.resetPlaceSearch()
    try check(map.detailSession == nil && next.state == .basic, "검색 종료 후 설명 유지")
  }

  /// 서명이 없는 응답과 일반 검색 및 빈 결과에 상세 서비스를 연결하지 않는다.
  ///
  /// - Throws: 추천 검색의 세션이 다른 결과에 남으면 실패한다.
  static func checkMapDetailScope() async throws {
    /// 일반 검색에도 일부러 동일한 서명 데이터를 반환한다.
    let fixture = try DetailIntegrationFixture()
    /// 검색 결과 종류에 따른 세션 교체를 확인할 지도다.
    let map = fixture.map
    try await fixture.submit()
    map.submitSearch(.nearby(center: self.end))
    try await self.wait("주변 결과 누락") {
      map.resultMode == .nearby && map.isResultsSheetVisible
    }
    try check(map.detailSession == nil, "주변 검색에 세션 유지")
    fixture.search.detailContext = nil
    try await fixture.submit()
    try check(map.detailSession == nil, "이전 형식에 상세 요청 허용")
    fixture.search.detailContext = .init(summary: "new", signature: "test")
    try await fixture.submit()
    fixture.search.places = []
    map.submitActivitySearch(fixture.input, center: self.end, at: fixture.probe.start)
    try await self.wait("빈 결과에서 이전 세션 유지") { map.detailSession == nil }
    try check(fixture.probe.requests.isEmpty, "선택 전 상세 요청")
  }
}
