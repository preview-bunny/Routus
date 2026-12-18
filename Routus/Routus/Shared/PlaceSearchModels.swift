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

/// 조건 검색에 사용할 남은 시간과 선호 활동을 담는다.
nonisolated struct RecommendationPreferences: Encodable, Equatable, Hashable, Sendable {
  /// 남은 시간 선택에 대응하는 서버 코드다.
  let availableTime: String?
  /// 우선 추천할 활동의 서버 코드다.
  let activityTypes: [String]?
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

/// 장소 목록과 활동 추천을 함께 제공할 수 있는지 나타내는 검색 응답이다.
nonisolated struct PlaceSearchResponse: Equatable, Sendable {
  /// 서버가 반환한 순서의 장소 목록이다.
  let places: [Place]
  /// 조건에 맞는 장소는 찾았지만 추천 활동을 생성하지 못한 경우 참이다.
  var recommendationUnavailable = false
  /// 조회 한도나 제한 시간으로 도보 시간을 평가하지 못한 후보가 남은 경우 참이다.
  var walkingEvaluationIncomplete = false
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

nonisolated struct Recommendation: Decodable, Equatable, Hashable, Sendable {
  let activityName: String
  let reason: String
  let estimatedDurationSeconds: Int?
  let estimatedCostKRWPerPerson: Int?
}

// MARK: - Favorites persistence

/// 즐겨찾기 저장소에서 장소를 기록하고 복원할 수 있게 한다.
extension Place: Codable {}
/// 즐겨찾기에 포함된 장소 부가 정보를 인코딩한다.
extension PlaceDetails: Encodable {}
/// 즐겨찾기와 함께 추천 활동을 인코딩한다.
extension Recommendation: Encodable {}
