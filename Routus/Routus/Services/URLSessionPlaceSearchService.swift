import Foundation

protocol PlaceSearchService {
  func search(_ request: PlaceSearchRequest) async throws -> PlaceSearchResponse
}

/// 백엔드 장소 검색을 설정하거나 실행할 때 발생하는 오류다.
enum PlaceSearchError: Error {
  /// 앱 실행 환경에 추천 서버 주소가 설정되지 않았다.
  case endpointUnavailable
  /// 서버가 시간 조건에 필요한 도보 시간을 확인하지 못했다.
  case walkingRouteUnavailable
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
      if httpResponse.statusCode == 503,
         let failure = try? JSONDecoder().decode(SearchErrorPayload.self, from: data),
         failure.error.code == "walking_route_unavailable" {
        throw PlaceSearchError.walkingRouteUnavailable
      }
      throw PlaceSearchError.httpStatus(httpResponse.statusCode)
    }

    let decoded = try JSONDecoder().decode(SearchPayload.self, from: data)
    return PlaceSearchResponse(
      places: decoded.places.map(\.place),
      recommendationUnavailable: decoded.recommendationStatus == "unavailable",
      walkingEvaluationIncomplete: decoded.searchStatus == "walking_evaluation_incomplete"
    )
  }
}

private struct SearchBody: Encodable {
  let mode: PlaceSearchMode
  let center: Coordinate
  let keyword: String?
  let filters: SearchFilters?
  /// 조건 검색에 선택한 시간 또는 활동이 있을 때 전달할 값이다.
  let recommendationPreferences: RecommendationPreferences?

  /// 검색 요청을 서버 요청 본문으로 변환한다.
  ///
  /// - Parameter request: 검색 모드에 따른 앱의 요청.
  init(_ request: PlaceSearchRequest) {
    switch request {
    case let .keyword(center, keyword, filters):
      self.mode = .keyword
      self.center = center
      self.keyword = keyword
      self.filters = filters
      self.recommendationPreferences = nil
    case let .conditions(center, keyword, filters, preferences):
      self.mode = .conditions
      self.center = center
      self.keyword = keyword
      self.filters = filters
      self.recommendationPreferences = preferences
    case let .nearby(center):
      self.mode = .nearby
      self.center = center
      self.keyword = nil
      self.filters = nil
      self.recommendationPreferences = nil
    }
  }
}

/// 장소 검색의 응답 본문을 디코딩한다.
private struct SearchPayload: Decodable {
  /// 서버가 반환한 장소 목록이다.
  let places: [PlacePayload]
  /// 추천 생성 없이 장소만 반환할 때 서버가 제공하는 상태다.
  let recommendationStatus: String?
  /// 도보 시간 조건을 평가하지 못한 후보가 남았을 때 서버가 제공하는 상태다.
  let searchStatus: String?
}

/// 장소 검색 오류의 서버 코드를 디코딩한다.
private struct SearchErrorPayload: Decodable {
  /// 서버에서 보낸 검색 오류다.
  let error: Detail

  /// 화면에 표시할 검색 오류 유형을 식별한다.
  struct Detail: Decodable {
    /// 서버 계약에 정의된 오류 코드다.
    let code: String
  }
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
