import Foundation

nonisolated struct Coordinate: Codable, Equatable, Hashable, Sendable {
  let latitude: Double
  let longitude: Double
}

nonisolated struct SearchFilters: Encodable, Equatable, Hashable, Sendable {
  var maxDistanceMeters: Int? = nil
  var maxBudgetKRWPerPerson: Int? = nil
}

nonisolated enum PlaceSearchMode: String, Encodable, Sendable {
  case keyword
  case conditions
  case nearby
}

nonisolated enum PlaceSearchRequest: Equatable, Hashable, Sendable {
  case keyword(center: Coordinate, keyword: String, filters: SearchFilters)
  case conditions(center: Coordinate, keyword: String?, filters: SearchFilters)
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
