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
    guard
      let input = ActivitySearchInput.submitted(
        criteria: criteria, includedIDs: nil, at: self.probe.start
      )
    else {
      throw Failure(description: "추천 입력 누락")
    }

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

    guard
      let first = map.detailSession
    else {
      throw Failure(description: "세션 누락")
    }

    try check(fixture.probe.requests.isEmpty, "목록에서 미리 요청")
    first.open(fixture.probe.place("A"))
    try await self.wait("상세 누락") { first.state != .loading }
    guard
      case .loaded = first.state
    else {
      throw Failure(description: "대체 상세 실패")
    }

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

    guard
      let next = map.detailSession,
      next !== first,
      first.state == .basic
    else {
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

/// 상세와 절약 대안의 화면 전환을 실제 검색 세션으로 재현한다.
extension Checks {
  /// 준비만으로 조회하지 않으며 대안에서 복귀할 때 원래 설명을 즉시 복원한다.
  ///
  /// - Throws: 다른 활동의 설명을 전달하거나 복귀 시 재전송하면 실패한다.
  static func checkDetailNavigation() async throws {
    /// 서버에 접근하지 않는 지도 검색이다.
    let fixture = try DetailIntegrationFixture()

    try await fixture.submit()

    /// 최초 상세에서 지도로 복귀할 때 사용할 탐색 상태다.
    let map = fixture.map
    map.prepareForDetailEntry()
    /// 지도에서 상세 화면으로 전달하는 첫 장소다.
    let place = fixture.probe.place("A")
    /// 즐겨찾기 저장소는 이번 검사 동안에만 유지한다.
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer {
      // 임시 파일 정리 실패가 검사 결과를 덮어쓰지 않게 한다.
      try? FileManager.default.removeItem(at: folder)
    }

    /// 실제 화면이 사용하는 상세 모델이다.
    let model = RecommendationDetailViewModel(
      place: place,
      store: try CoreDataFavoritesStore(storeURL: folder.appendingPathComponent("test.sqlite")),
      context: map.recommendationContext(for: place)
    )

    guard
      let first = model.explanation,
      let other = map.recommendationContext(for: fixture.probe.place("C"))?.explanation
    else {
      throw Failure(description: "지도와 상세 연결 누락")
    }

    /// 뒤에 남은 첫 화면으로 다른 장소의 설명이 전달되지 않아야 한다.
    var delivered: [String] = []
    first.onChange = { state in
      if case let .loaded(detail) = state {
        delivered.append(detail.placeID)
      }
    }
    try check(first.state == .basic && fixture.probe.requests.isEmpty, "화면 준비 중 전송")
    map.showDetailExplanation(first)
    try check(first.state == .loading, "최초 로딩 누락")
    try await self.wait("첫 설명 누락") { delivered == ["A"] }
    map.showDetailExplanation(other)
    try await self.wait("대안 누락") { other.state != .loading }
    guard
      case let .loaded(detail) = other.state
    else {
      throw Failure(description: "대안 실패")
    }

    try check(first.state == .basic && detail.placeID == "C", "대안과 최초 선택 혼동")
    map.showDetailExplanation(first)
    try check(delivered == ["A", "A"], "뒤로 가기 시 캐시 복원 실패")
    try check(fixture.probe.requests.map(\.placeID) == ["A", "C"], "복귀 시 추가 전송")
    map.showDetailExplanation(nil)
    map.restoreAfterDetail()
    try check(first.state == .basic && map.isResultsSheetVisible, "지도 복귀 오류")
  }

  /// 숨긴 비교 대상을 유지하고 현재 화면에서만 재시도를 허용한다.
  ///
  /// - Throws: 숨김이 유실되거나 요청이 중복되면 실패한다.
  static func checkBoundDetailRetry() async throws {
    /// 첫 요청에서 실패를 재현할 모의 서비스다.
    let fixture = try DetailIntegrationFixture()

    try await fixture.submit()

    /// 네 번째 장소를 숨긴 검색이다.
    let map = fixture.map
    map.updateDetailPreferences(hiddenPlaceIDs: ["D"])
    guard
      let binding = map.recommendationContext(for: fixture.probe.place("A"))?.explanation
    else {
      throw Failure(description: "상세 연결 누락")
    }

    fixture.probe.fail = true
    map.showDetailExplanation(binding)
    try await self.wait("실패 누락") { binding.state == .retryable }
    fixture.probe.fail = false
    binding.retry()
    try await self.wait("재시도 미완료") { binding.state != .loading }
    guard
      case let .loaded(detail) = binding.state
    else {
      throw Failure(description: "복구 실패")
    }

    try check(detail.comparisons.map(\.placeID) == ["B"], "숨긴 장소 재노출")
    try check(fixture.probe.requests.allSatisfy { $0.hiddenPlaceIDs == ["D"] }, "숨김 전송 누락")
    try check(fixture.search.count == 1 && fixture.probe.requests.count == 2, "목록 재조회")
    map.showDetailExplanation(nil)
    binding.retry()
    try check(binding.state == .basic && fixture.probe.requests.count == 2, "이탈 후 재시도")
  }
}

/// 마이페이지와 동일한 활동 저장소의 동의 변경을 확인한다.
extension Checks {
  /// 동의 철회와 전체 기록 삭제 모두 표시 중인 설명과 이전 캐시를 제거해야 한다.
  ///
  /// - Throws: 이전 동의가 재사용되거나 숨김 정보가 유실되면 실패한다.
  static func checkDetailStoreConsent() async throws {
    /// 실제 사용자 기록과 격리된 활동 저장 경로다.
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer {
      // 임시 파일 정리 실패가 검사 결과를 덮어쓰지 않게 한다.
      try? FileManager.default.removeItem(at: folder)
    }
    /// 데이터 저장이 완료된 동의만 검색에 적용한다.
    let store = try FileActivityStore(fileURL: folder.appendingPathComponent("activity.json"))
    try store.setPreferencesEnabled(true)
    /// 실제 지도와 저장소를 연결하고 외부 통신만 대체한다.
    let fixture = try DetailIntegrationFixture()
    /// 최초 동의를 읽고 이후 변경을 받을 지도다.
    let map = fixture.map
    map.observeDetailPreferences(in: store)

    try await fixture.submit()

    map.updateDetailPreferences(hiddenPlaceIDs: ["D"])
    guard
      let binding = map.recommendationContext(for: fixture.probe.place("A"))?.explanation
    else {
      throw Failure(description: "동의 검사 연결 실패")
    }

    map.showDetailExplanation(binding)
    try await self.wait("동의 설명 누락") { binding.state != .loading }
    guard
      case let .loaded(first) = binding.state,
      first.personalization != nil
    else {
      throw Failure(description: "초기 동의 미반영")
    }

    try store.setPreferencesEnabled(false)
    try check(binding.state == .loading, "철회 직후 이전 설명 노출")
    try await self.wait("미동의 설명 누락") { binding.state != .loading }
    guard
      case let .loaded(second) = binding.state,
      second.personalization == nil
    else {
      throw Failure(description: "미동의 설명에 개인화 포함")
    }

    try store.setPreferencesEnabled(true)
    try await self.wait("재동의 미반영") { binding.state != .loading }
    try store.clearHistory()
    try check(binding.state == .loading, "기록 삭제 후 이전 설명 노출")
    try await self.wait("기록 삭제 후 설명 미갱신") { binding.state != .loading }
    try check(fixture.probe.requests.map(\.allowPersonalization) == [true, false, true, false],
              "동의 변경 전달 오류")
    try check(fixture.probe.requests.allSatisfy { $0.hiddenPlaceIDs == ["D"] }, "동의 변경 중 숨김 유실")
  }
}
