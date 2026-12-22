import Foundation

/// 네트워크나 기기 시계 없이 상세 표시 상태를 검사한다.
private extension DetailProbe {
  /// 정상 추천과 조건 기준 대체 추천에 같은 검색을 제공한다.
  ///
  /// - Parameter fallback: 서버가 순위를 대신 결정한 검색인지 나타낸다.
  /// - Returns: 처음 세 곳과 펼치기 전의 네 번째 후보를 담은 세션이다.
  /// - Throws: 유효한 검색을 등록하지 못하면 실패한다.
  func session(fallback: Bool = false) throws -> RecommendationDetailSession {
    /// 상세 설명은 선택한 시점에만 요청해야 한다.
    let response = PlaceSearchResponse(
      places: ["A", "B", "C", "D"].map(self.place),
      recommendationUnavailable: fallback,
      detailContext: .init(summary: "signed", signature: "test")
    )

    guard
      let session = RecommendationDetailSession(
        service: self,
        response: response,
        deadline: self.start.addingTimeInterval(1860),
        allowPersonalization: true,
        now: { self.start.addingTimeInterval(self.elapsed) }
      )
    else {
      throw Failure(description: "상세 검색 세션 생성 실패")
    }

    return session
  }
}

/// 기본 정보와 별개인 설명의 상태 전환과 요청 횟수를 확인한다.
extension Checks {
  /// 비동기 응답을 고정 지연 없이 기다린다.
  ///
  /// - Parameter ready: 확인할 상태에 도달했는지 검사한다.
  /// - Throws: 제한 시간 안에 상태가 바뀌지 않으면 발생한다.
  private static func waitForDetail(_ ready: () -> Bool) async throws {
    /// 무한 대기를 막기 위한 시각이다.
    let limit = ContinuousClock.now.advanced(by: .seconds(3))
    while !ready() {
      guard
        ContinuousClock.now < limit
      else {
        throw Failure(description: "상세 상태 대기 초과")
      }

      await Task.yield()
    }
  }

  /// 서비스나 검색 근거가 없을 때 기본 정보만 표시한다.
  ///
  /// - Throws: 초기화에 성공하거나 선택하지 않은 활동을 요청하면 실패한다.
  static func checkBasicDetailSession() throws {
    /// 요청 횟수를 관찰하는 서비스다.
    let probe = DetailProbe()
    /// 요약이 없는 이전 검색 결과다.
    let legacy = PlaceSearchResponse(places: [probe.place("A")])
    try check(
      RecommendationDetailSession(service: probe, response: legacy, deadline: probe.start) == nil,
      "요약 없는 검색에 상세 허용"
    )
    /// 서비스가 없는 환경에서 받은 검색 결과다.
    var signed = legacy
    signed.detailContext = .init(summary: "signed", signature: "test")
    try check(
      RecommendationDetailSession(service: nil, response: signed, deadline: probe.start) == nil,
      "서비스 없는 검색에 상세 허용"
    )
    /// 검색 밖의 선택도 전송하지 않는다.
    let session = try probe.session()
    session.open(probe.place("outside"))
    session.retry()
    try check(session.state == .basic && probe.requests.isEmpty, "검색 밖의 활동 조회")
  }

  /// 서버 대체 추천도 진입하면 조회하고 같은 검색에서는 즉시 재사용한다.
  ///
  /// - Throws: 상태 알림이나 전송 횟수가 다르면 실패한다.
  static func checkDetailSessionReuse() async throws {
    /// 대체 추천에 사용할 서비스다.
    let probe = DetailProbe()
    /// 캐시는 화면을 닫아도 검색 종료까지 유지한다.
    let session = try probe.session(fallback: true)
    /// 같은 선택을 반복해도 로딩은 한 번만 표시한다.
    var states: [RecommendationDetailState] = []
    session.onChange = { states.append($0) }
    try check(probe.requests.isEmpty && session.state == .basic, "상세 미리 요청")
    session.open(probe.place("A"))
    session.open(probe.place("A"))
    session.retry()
    try await self.waitForDetail { session.state != .loading }
    guard
      case let .loaded(detail) = session.state
    else {
      throw Failure(description: "상세 누락")
    }

    try check(states == [.loading, .loaded(detail)], "로딩과 성공 알림 순서 오류")
    session.close()
    session.open(probe.place("A"))
    try check(session.state == .loaded(detail) && probe.requests.count == 1, "복귀 시 재요청")
    session.reset()
    session.open(probe.place("A"))
    try check(session.state == .basic && probe.requests.count == 1, "종료한 검색 재사용")
  }

  /// 일시 실패에서만 사용자 요청으로 재전송한다.
  ///
  /// - Throws: 자동 재시도하거나 복구하지 못하면 실패한다.
  static func checkDetailSessionRetry() async throws {
    /// 첫 요청만 실패하도록 제어한다.
    let probe = DetailProbe()
    /// 기존 목록을 다시 요청하지 않고 상세만 재시도한다.
    let session = try probe.session()
    probe.fail = true
    session.open(probe.place("A"))
    try await self.waitForDetail { session.state == .retryable }
    session.refresh()
    try check(probe.requests.count == 1 && session.state == .retryable, "자동 재시도")
    probe.fail = false
    session.retry()
    session.retry()
    try await self.waitForDetail { session.state != .loading }
    guard
      case .loaded = session.state
    else {
      throw Failure(description: "재시도 실패")
    }

    try check(probe.requests.count == 2, "재시도 중복")
  }

  /// 시간과 숨김 상태를 갱신하더라도 비교만 제거하고 다시 생성하지 않는다.
  ///
  /// - Throws: 비교 대상, 만료 상태 또는 호출 횟수가 다르면 실패한다.
  static func checkDetailSessionVisibility() async throws {
    /// B는 60초, A와 D는 600초까지 출발할 수 있다.
    let probe = DetailProbe()
    /// 전체 후보를 보관하는 검색이다.
    let session = try probe.session()
    session.open(probe.place("A"))
    try await self.waitForDetail { session.state != .loading }
    probe.elapsed = 61
    session.refresh()
    guard
      case let .loaded(first) = session.state
    else {
      throw Failure(description: "설명 누락")
    }

    try check(first.comparisons.map(\.placeID) == ["D"], "만료 제외와 4위 비교 실패")
    session.update(hiddenPlaceIDs: ["D"], allowPersonalization: true)
    guard
      case let .loaded(next) = session.state
    else {
      throw Failure(description: "설명 소실")
    }

    try check(next.comparisons.isEmpty && first.reason == next.reason, "숨김 반영 실패")
    probe.elapsed = 601
    session.refresh()
    session.retry()
    try check(session.state == .expired && probe.requests.count == 1, "만료 후 재요청")
  }

  /// 동의 철회 즉시 기존 설명을 제거하며 새 요청에도 숨김 상태를 전달한다.
  ///
  /// - Throws: 철회한 동의나 숨긴 후보를 다시 사용하면 실패한다.
  static func checkDetailSessionConsent() async throws {
    /// 요청에 담긴 동의를 확인한다.
    let probe = DetailProbe()
    /// 처음에는 동의한 검색이다.
    let session = try probe.session()
    session.open(probe.place("A"))
    try await self.waitForDetail { session.state != .loading }
    guard
      case let .loaded(first) = session.state,
      first.personalization != nil
    else {
      throw Failure(description: "동의한 설명 누락")
    }

    session.update(hiddenPlaceIDs: ["D"], allowPersonalization: false)
    try check(session.state == .loading, "철회 후 이전 설명 유지")
    try await self.waitForDetail { session.state != .loading }
    guard
      case let .loaded(next) = session.state
    else {
      throw Failure(description: "설명 누락")
    }

    try check(next.personalization == nil && probe.requests.last?.allowPersonalization == false,
              "동의 철회 실패")
    try check(probe.requests.last?.hiddenPlaceIDs == ["D"], "숨김 미전달")
    session.update(hiddenPlaceIDs: ["A"], allowPersonalization: false)
    try check(session.state == .basic && probe.requests.count == 2, "숨긴 선택 유지")
  }

  /// 이전 선택의 늦은 응답이 새 선택의 상태를 덮어쓰지 않아야 한다.
  ///
  /// - Throws: 이전 설명이 표시되거나 새 선택이 취소되면 실패한다.
  static func checkDetailSessionSwitch() async throws {
    /// 최초 전송만 보류한다.
    let probe = DetailProbe()
    /// 새 상세로 전환할 때도 같은 검색을 유지한다.
    let session = try probe.session()
    probe.hold = true
    session.open(probe.place("A"))
    try await self.waitForDetail { probe.pause != nil }
    session.open(probe.place("C"))
    probe.release()
    try await self.waitForDetail { session.state != .loading }
    guard
      case let .loaded(detail) = session.state
    else {
      throw Failure(description: "전환 실패")
    }

    try check(detail.placeID == "C" && probe.requests.count == 2, "이전 상세 노출")
  }
}
