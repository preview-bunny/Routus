import Foundation

protocol PlaceSearchService {
  func search(_ request: PlaceSearchRequest) async throws -> PlaceSearchResponse
}

enum PlaceSearchError: Error {
  case nonHTTPResponse
  case httpStatus(Int)
}

struct URLSessionPlaceSearchService {
  private let endpoint: URL
  private let session: URLSession

  init(endpoint: URL, session: URLSession = .shared) {
    self.endpoint = endpoint
    self.session = session
  }
}

extension URLSessionPlaceSearchService: PlaceSearchService {
  func search(_ request: PlaceSearchRequest) async throws -> PlaceSearchResponse {
    var urlRequest = URLRequest(url: self.endpoint)
    urlRequest.httpMethod = "POST"
    urlRequest.setValue("application/json", forHTTPHeaderField: "Content-Type")
    urlRequest.httpBody = try JSONEncoder().encode(SearchBody(request))

    let (data, response) = try await self.session.data(for: urlRequest)
    guard let httpResponse = response as? HTTPURLResponse else {
      throw PlaceSearchError.nonHTTPResponse
    }
    guard (200..<300).contains(httpResponse.statusCode) else {
      throw PlaceSearchError.httpStatus(httpResponse.statusCode)
    }

    let decoded = try JSONDecoder().decode(SearchPayload.self, from: data)
    return PlaceSearchResponse(places: decoded.places.map(\.place))
  }
}

private struct SearchBody: Encodable {
  let mode: PlaceSearchMode
  let center: Coordinate
  let keyword: String?
  let filters: SearchFilters?

  init(_ request: PlaceSearchRequest) {
    switch request {
    case let .keyword(center, keyword, filters):
      self.mode = .keyword
      self.center = center
      self.keyword = keyword
      self.filters = filters
    case let .conditions(center, keyword, filters):
      self.mode = .conditions
      self.center = center
      self.keyword = keyword
      self.filters = filters
    case let .nearby(center):
      self.mode = .nearby
      self.center = center
      self.keyword = nil
      self.filters = nil
    }
  }
}

private struct SearchPayload: Decodable {
  let places: [PlacePayload]
}

private struct PlacePayload: Decodable {
  let id: String
  let name: String
  let category: String
  let latitude: Double
  let longitude: Double
  let distanceMeters: Int?
  let details: PlaceDetails?
  let recommendation: Recommendation?

  var place: Place {
    Place(
      id: self.id,
      name: self.name,
      category: self.category,
      coordinate: Coordinate(latitude: self.latitude, longitude: self.longitude),
      distanceMeters: self.distanceMeters,
      details: self.details,
      recommendation: self.recommendation
    )
  }
}
