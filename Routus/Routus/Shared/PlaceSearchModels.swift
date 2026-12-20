import Foundation

nonisolated struct Coordinate: Codable, Equatable, Hashable, Sendable {
  let latitude: Double
  let longitude: Double
}

nonisolated struct SearchFilters: Encodable, Equatable, Hashable, Sendable {
  /// 앱에서 주변 장소를 검색할 때 쓰는 기본 반경으로, 단위는 미터다.
  static let defaultRadiusMeters = 500

  var maxDistanceMeters: Int? = nil
  var maxBudgetKRWPerPerson: Int? = nil
}

/// 기존 시간 코드 또는 분과 마감 시각을 사용하는 추천 조건이다.
nonisolated struct RecommendationPreferences: Encodable, Equatable, Hashable, Sendable {
  /// 이전 앱에서 선택한 시간 구간의 서버 코드다.
  var availableTime: String? = nil
  /// 최초 제출한 시간으로 5분 단위의 5~180분이다.
  var availableMinutes: Int? = nil
  /// 재시도와 새 추천에서도 유지하는 최초 마감 시각이다.
  var deadline: Date? = nil
  /// 우선 추천할 활동의 서버 코드다.
  var activityTypes: [String]? = nil
  /// 이번 요청에서 실내 활동을 우선할지 나타낸다.
  var preferIndoor: Bool? = nil
  /// 취향 반영에 동의한 경우만 보내는 상위 두 유형이다.
  var preferredActivityTypes: [String]? = nil
  /// 생략하면 전체 장소, 빈 배열이면 대상이 없는 검색이다.
  var includedPlaceIDs: [String]? = nil
  /// 이미 공개하거나 숨긴 장소로, 포함 목록보다 우선한다.
  var excludedPlaceIDs: [String]? = nil
}

nonisolated enum PlaceSearchMode: String, Encodable, Sendable {
  case keyword
  case conditions
  case nearby
}

nonisolated enum PlaceSearchRequest: Equatable, Hashable, Sendable {
  case keyword(center: Coordinate, keyword: String, filters: SearchFilters)
  /// 기준 좌표와 필터 및 선택한 추천 조건으로 장소를 찾는다.
  case conditions(
    center: Coordinate,
    keyword: String?,
    filters: SearchFilters,
    preferences: RecommendationPreferences? = nil
  )
  case nearby(center: Coordinate)
}

/// 이번 검색의 상세 요청에만 사용하고 장소나 즐겨찾기에 저장하지 않는 서버 발급 정보다.
nonisolated struct RecommendationDetailContext: Codable, Equatable, Sendable {
  /// 앱에서 해석하거나 재구성하지 않는 검색 요약이다.
  let summary: String
  /// 서버가 검색 요약과 함께 확인할 서명이다.
  let signature: String
}

/// 장소 목록과 활동 추천을 함께 제공할 수 있는지 나타내는 검색 응답이다.
nonisolated struct PlaceSearchResponse: Equatable, Sendable {
  /// 서버가 반환한 순서의 장소 목록이다.
  let places: [Place]
  /// AI 추천을 제공할 수 없어 조건 기준 활동 또는 기존 장소만 반환한 경우 참이다.
  var recommendationUnavailable = false
  /// 조회 한도나 제한 시간으로 도보 시간을 평가하지 못한 후보가 남은 경우 참이다.
  var walkingEvaluationIncomplete = false
  /// 이전 서버 응답이나 상세를 제공하지 않는 검색에서는 nil이다.
  var detailContext: RecommendationDetailContext? = nil
}

nonisolated struct Place: Equatable, Hashable, Sendable {
  let id: String
  let name: String
  let category: String
  let coordinate: Coordinate
  let distanceMeters: Int?
  let details: PlaceDetails?
  let recommendation: Recommendation?
}

nonisolated struct PlaceDetails: Decodable, Equatable, Hashable, Sendable {
  let address: String?
  let summary: String?
  let imageURL: URL?
  let rating: Double?
  let reviewCount: Int?
  let openingHoursText: String?
  let priceKRWPerPerson: Int?

  private enum CodingKeys: String, CodingKey {
    case address, summary, rating, reviewCount, openingHoursText, priceKRWPerPerson
    case imageURL = "imageUrl"
  }
}

/// 장소에서 할 수 있는 활동과 최종 검증 당시의 시간·비용을 담는다.
nonisolated struct Recommendation: Decodable, Equatable, Hashable, Sendable {
  /// 장소 데이터의 활동을 식별하며 개별 실행 기록과 구분한다.
  var activityID: String? = nil
  /// 선호도와 통계에 사용하는 활동 유형 코드다.
  var activityType: String? = nil
  /// 사용자에게 표시할 활동 이름이다.
  let activityName: String
  /// 서버가 매긴 1부터 시작하는 추천 순위다.
  var rank: Int? = nil
  /// 조건 기준 추천은 AI 이유를 생략한다.
  var reason: String? = nil
  /// 기준점에서 목적지까지 편도 도보 시간이며 단위는 초다.
  var walkingDurationSeconds: Int? = nil
  /// 현장 활동 시간이며 단위는 초다.
  let estimatedDurationSeconds: Int?
  /// 도보와 현장 활동을 합한 시간이며 단위는 초다.
  var totalDurationSeconds: Int? = nil
  /// 1인 필수 비용이며 단위는 원이다. 미확인과 무료를 구분한다.
  let estimatedCostKRWPerPerson: Int?
  /// 서버가 마지막으로 활동 가능 여부를 확인한 시각이다.
  var calculatedAt: Date? = nil
  /// 활동 종료까지 영업 일정을 확인했는지 나타낸다.
  var hoursVerified: Bool? = nil
  /// 적용한 영업 구간이 시작되는 시각이다.
  var earliestArrivalAt: Date? = nil
  /// 마감과 영업 일정에 맞춰 입장할 수 있는 마지막 시각이다.
  var latestArrivalAt: Date? = nil
}

// MARK: - Favorites persistence

/// 즐겨찾기 저장소에서 장소를 기록하고 복원할 수 있게 한다.
extension Place: Codable {}
/// 즐겨찾기에 포함된 장소 부가 정보를 인코딩한다.
extension PlaceDetails: Encodable {}
/// 즐겨찾기와 함께 추천 활동을 인코딩한다.
extension Recommendation: Encodable {}
