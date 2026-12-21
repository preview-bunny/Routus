import Foundation

/// 검색과 별도로 제공하는 상세 설명 계약을 확인한다.
extension Checks {
  /// 검색에서 받은 요약은 변경 없이 전송하고 상세 정보가 손상돼도 목록은 유지한다.
  ///
  /// - Throws: 검색 응답이나 요청 본문이 공통 계약과 다르면 발생한다.
  static func checkDetailContext() throws {
    /// 이전 목록과 같은 장소에 선택 필드만 추가한 응답이다.
    let base = """
      {"places":[{"id":"a","name":"카페","category":"카페","latitude":37,"longitude":127}]
      """

    /// 상세 정보가 없거나 불완전한 경우를 함께 검사한다.
    for suffix in [
      "}", #","detailContext":null}"#, #","detailContext":{"summary":"a"}}"#,
      #","detailContext":{"summary":" ","signature":"b"}}"#, #","detailContext":123}"#
    ] {
      /// 손상된 선택 정보가 있는 검색 결과다.
      let response = try PlaceSearchResponse.decode(
        status: 200,
        data: Data((base + suffix).utf8),
        requiresActivity: false
      )

      try check(response.detailContext == nil && response.places.count == 1, suffix)
    }
    /// 앱이 해석하지 않고 다시 보내야 하는 예시 문자열이다.
    let suffix = #","detailContext":{"summary":"a+/=","signature":"test-only"}}"#

    /// 상세 요청에 사용할 원본이다.
    let decoded = try PlaceSearchResponse.decode(
      status: 200,
      data: Data((base + suffix).utf8),
      requiresActivity: false
    )

    guard
      let context = decoded.detailContext
    else {
      throw Failure(description: "검색 요약 누락")
    }

    /// 동의를 따로 전달하지 않은 요청이다.
    let request = RecommendationDetailRequest(
      detailContext: context,
      placeID: "a",
      activityID: "a:rest:0",
      hiddenPlaceIDs: []
    )

    /// 실제 JSON으로 변환한 결과다.
    let data = try JSONEncoder().encode(request)
    /// 전송 대상 필드만 포함하는지 검사할 객체다.
    let body = try JSONSerialization.jsonObject(with: data) as? [String: Any]
    try check(body?["allowPersonalization"] == nil, "동의 기본값 오류")
    try check(context.summary == "a+/=" && context.signature == "test-only", "요약 변경")
    /// 서버에 보낸 조건을 복원한 값이다.
    let restored = try JSONDecoder().decode(RecommendationDetailRequest.self, from: data)
    try check(restored == request, "요청 복원 실패")
  }
}

/// 문서와 앱이 공유하는 상세 설명 사례를 기존 목록에 대조한다.
extension Checks {
  /// 정상 및 대체 추천의 상세 성공과 서로 다른 실패 응답을 검사한다.
  ///
  /// - Throws: 사례 내용, 원본 활동 또는 오류 구분이 다르면 발생한다.
  static func checkDetailCases() async throws {
    /// 화면이 서로 다른 방식으로 처리할 성공 사례와 예상 비교 개수다.
    let counts = [
      "normal": 1, "noPersonalization": 1, "noComparison": 0, "twoComparisons": 2,
      "noWeather": 1, "fallback": 0, "comparisonRemoved": 1
    ]

    /// 목록이 유지되는 세 가지 실패 유형이다.
    let errors: [String: RecommendationDetailError] = [
      "invalid": .invalidRequest, "expired": .expired, "unavailable": .unavailable
    ]

    for (id, error) in errors {
      /// 오류 응답을 재생할 서비스다.
      let service = try SampleRecommendationDetailService(caseID: id)

      do {
        _ = try await service.detail(service.request)

        throw Failure(description: "오류 응답을 성공 처리함: \(id)")
      } catch let received as RecommendationDetailError {
        try check(received == error, id)
      }
    }
    for (id, count) in counts {
      /// 상세 요청과 연결된 검색 사례를 함께 준비한다.
      let service = try SampleRecommendationDetailService(caseID: id)
      /// 활동 ID와 시간은 원래 목록에서 가져온다.
      let search = try SamplePlaceSearchService(caseID: service.searchCaseID)

      /// 표시 중인 전체 후보를 포함하는 목록 응답이다.
      let list = try await search.search(
        .conditions(center: self.start, keyword: nil, filters: .init())
      )

      /// 실제 상세 서비스와 같은 경로로 응답을 받는다.
      let detail = try await service.detail(service.request)

      guard
        let place = list.places.first(where: { $0.id == detail.placeID }),
        let activity = place.recommendation
      else {
        throw Failure(description: id)
      }

      try check(list.recommendationUnavailable == (id == "fallback"), id)
      try check((activity.reason == nil) == (id == "fallback"), id)
      try check(activity.activityID == detail.activityID && !detail.reason.isEmpty, id)
      try check(detail.comparisons.count == count && !detail.keywords.isEmpty, id)
      try check((detail.personalization == nil) == (id == "noPersonalization"), id)
      /// 단계 시간은 도보를 포함하지 않는 현장 시간과 일치해야 한다.
      let seconds = detail.steps.reduce(0) { $0 + $1.minutes * 60 }
      try check(seconds == activity.estimatedDurationSeconds, id)
      if id == "noWeather" {
        try check(!detail.reason.contains("비") && !detail.reason.contains("날씨"), id)
      }
      for comparison in detail.comparisons {
        try check(list.places.contains { place in
          place.id == comparison.placeID
            && place.recommendation?.activityID == comparison.activityID
        }, id)
        try check(!comparison.advantage.isEmpty && !comparison.tradeoff.isEmpty, id)
      }
    }
  }

  /// 비교 한 곳이 숨겨져도 다른 설명은 같고 잘못된 응답은 거부해야 한다.
  ///
  /// - Throws: 동의하지 않은 개인화나 다른 장소의 설명이 노출되면 발생한다.
  static func checkDetailRestrictions() async throws {
    /// 두 후보를 비교하는 원래 설명이다.
    let original = try SampleRecommendationDetailService(caseID: "twoComparisons")
    /// 그중 하나를 숨긴 뒤의 기대 결과다.
    let removed = try SampleRecommendationDetailService(caseID: "comparisonRemoved")

    /// 최초 설명의 다른 부분은 유지한다.
    let before = try await original.detail(original.request)

    /// 숨긴 비교만 없는 설명이다.
    let after = try await removed.detail(removed.request)

    try check(original.request.detailContext == removed.request.detailContext, "검색 변경")
    try check(after.reason == before.reason && after.steps == before.steps, "기존 설명 변경")
    try check(after.comparisons == before.comparisons.filter { comparison in
      !removed.request.hiddenPlaceIDs.contains(comparison.placeID)
    }, "숨긴 비교 제거 실패")
    /// 이전 응답을 현재 요청에 그대로 사용할 수 없는 경우다.
    let data = try JSONEncoder().encode(before)
    /// 사용자가 설명 요청 전에 동의를 철회한 경우다.
    var withdrawn = original.request
    withdrawn.allowPersonalization = false
    /// 다른 활동에 대한 요청이다.
    let other = try SampleRecommendationDetailService(caseID: "noComparison")
    for request in [withdrawn, removed.request, other.request] {
      do {
        _ = try RecommendationDetail.decode(status: 200, data: data, for: request)
        throw Failure(description: "현재 요청과 맞지 않는 설명 적용")
      } catch RecommendationDetailError.invalidResponse {}
    }
  }
}
