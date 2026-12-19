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
    guard let context = decoded.detailContext else { throw Failure(description: "검색 요약 누락") }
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
