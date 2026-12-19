import Foundation

/// 상세를 열 때 검색 요약과 선택한 활동, 현재 제한 조건만 보낸다.
nonisolated struct RecommendationDetailRequest: Codable, Equatable, Sendable {
  /// 목록에서 받은 원본 요약과 서명이다.
  let detailContext: RecommendationDetailContext
  /// 설명을 요청한 장소다.
  let placeID: String
  /// 해당 장소에서 선정된 활동이다.
  let activityID: String
  /// 이번 검색에서 사용자가 숨긴 장소들이다.
  let hiddenPlaceIDs: [String]
  /// 검색 당시 허용된 취향을 지금도 사용할 수 있는지 나타낸다. 생략하면 허용하지 않는다.
  var allowPersonalization: Bool? = nil
}

/// 목록의 순위나 비용을 변경하지 않고 한 활동을 설명한다.
nonisolated struct RecommendationDetail: Codable, Equatable, Sendable {
  /// 확정된 현장 활동의 한 단계다.
  struct Step: Codable, Equatable, Sendable {
    /// 도보를 제외한 단계별 활동 시간이며 단위는 분이다.
    let minutes: Int
    /// 이 단계에서 할 일이다.
    let text: String
  }

  /// 선택한 활동과 다른 후보 한 곳을 비교한 설명이다.
  struct Comparison: Codable, Equatable, Sendable {
    /// 비교 대상 장소다.
    let placeID: String
    /// 같은 검색에서 해당 장소에 선정된 활동이다.
    let activityID: String
    /// 대안에 비해 선택한 활동이 유리한 점이다.
    let advantage: String
    /// 대안에 비해 선택한 활동이 아쉬운 점이다.
    let tradeoff: String
  }

  /// 설명의 대상 장소다.
  let placeID: String
  /// 설명의 대상 활동이다.
  let activityID: String
  /// 검색 조건에 맞춰 이 활동을 제안한 이유다.
  let reason: String
  /// 현장에서 수행할 순서대로 정렬한 활동 단계다.
  let steps: [Step]
  /// 동의한 취향에 근거가 있을 때만 제공하는 설명이다.
  let personalization: String?
  /// 선택한 장소와 비교할 다른 후보 최대 두 곳이다.
  let comparisons: [Comparison]
  /// 활동의 특징을 요약한 단어들이다.
  let keywords: [String]
}

/// 목록 검색과 독립적으로 처리할 상세 요청 실패다.
nonisolated enum RecommendationDetailError: Error, Equatable {
  /// 요청이나 선택 조합이 잘못되어 같은 요청을 반복할 수 없다.
  case invalidRequest
  /// 선택한 활동의 입장 또는 종료 가능 시각이 지났다.
  case expired
  /// 통신 또는 생성 실패로 상세 설명만 다시 요청할 수 있다.
  case unavailable
  /// 응답 형식이나 활동 근거가 맞지 않아 설명을 표시할 수 없다.
  case invalidResponse
}

/// 샘플과 실제 통신에서 같은 방식으로 상세 설명을 조회한다.
protocol RecommendationDetailService {
  /// 현재 선택한 활동 하나의 설명을 가져온다.
  ///
  /// - Parameter request: 목록에서 받은 요약과 선택 정보다.
  /// - Returns: 원래 활동에 덧붙일 설명이다.
  /// - Throws: 상세 요청 실패 또는 작업 취소 시 발생한다.
  func detail(_ request: RecommendationDetailRequest) async throws -> RecommendationDetail
}
