import Foundation

nonisolated struct Coordinate: Codable, Equatable, Hashable, Sendable {
  let latitude: Double
  let longitude: Double
}

nonisolated struct SearchFilters: Encodable, Equatable, Hashable, Sendable {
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

nonisolated struct PlaceSearchResponse: Equatable, Sendable {
  let places: [Place]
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
