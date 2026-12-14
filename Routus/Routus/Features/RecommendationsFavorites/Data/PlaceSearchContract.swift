import Foundation

struct Coordinate: Codable {
  let latitude: Double
  let longitude: Double
}

struct SearchFilters: Equatable {
  var maxDistanceMeters: Int?
  var maxBudgetKRWPerPerson: Int?
}

enum PlaceSearchRequest {
  case keyword(center: Coordinate, keyword: String, filters: SearchFilters)
  case conditions(center: Coordinate, keyword: String?, filters: SearchFilters)
  case nearby(center: Coordinate)
}

enum PlaceSearchMode {
  case keyword
  case conditions
  case nearby
}

struct PlaceSearchResponse {
  let places: [Place]
}

struct Place: Codable {
  let id: String
  let name: String
  let category: String
  let coordinate: Coordinate
  let distanceMeters: Int?
  let details: PlaceDetails?
  let recommendation: Recommendation?
}

struct PlaceDetails: Codable {
  var address: String?
  var summary: String?
  var imageURL: URL?
  var rating: Double?
  var reviewCount: Int?
  var openingHoursText: String?
  var priceKRWPerPerson: Int?
}

struct Recommendation: Codable {
  let activityName: String
  let reason: String
  let estimatedDurationSeconds: Int?
  let estimatedCostKRWPerPerson: Int?
}

struct FavoritePlace {
  let place: Place
  let recommendation: Recommendation?
}

protocol PlaceSearchService {
  func search(_ request: PlaceSearchRequest) async throws -> PlaceSearchResponse
}

@MainActor
protocol FavoritesStore {
  func loadFavorites() throws -> [FavoritePlace]
  func save(_ place: Place, recommendation: Recommendation?) throws
}
