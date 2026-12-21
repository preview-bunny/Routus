import Foundation

/// 장소 검색과 같은 서버의 추천 상세 설명을 제공한다.
protocol PlaceSearchService {
  /// 이 검색 응답의 서명을 검증할 수 있는 상세 서비스다.
  var recommendationDetailService: (any RecommendationDetailService)? { get }

  /// 지정한 조건에 맞는 장소를 검색한다.
  ///
  /// - Parameter request: 검색 모드와 조건이다.
  /// - Returns: 검색 결과와 선택적인 상세 요청 정보다.
  /// - Throws: 요청이 잘못되었거나 검색에 실패하면 발생한다.
  func search(_ request: PlaceSearchRequest) async throws -> PlaceSearchResponse
}

/// 상세 API가 없는 로컬 검색은 기본 장소 정보만 제공한다.
extension PlaceSearchService {
  /// 별도의 서버 주소를 추측해 서명된 검색 정보를 보내지 않는다.
  var recommendationDetailService: (any RecommendationDetailService)? { nil }
}

/// 백엔드 장소 검색을 설정하거나 실행할 때 발생하는 오류다.
enum PlaceSearchError: Error {
  /// 요청 조건을 수정해야 한다.
  case invalidRequest
  /// 서버가 장소 데이터를 가져오지 못했다.
  case placeDataUnavailable
  /// 신규 추천의 필수 정보나 시간 합계가 올바르지 않다.
  case invalidRecommendation
  /// 장소 검색 서버 주소 형식이 잘못되었다.
  case endpointUnavailable
  /// 서버가 시간 조건에 필요한 도보 시간을 확인하지 못했다.
  case walkingRouteUnavailable
  /// HTTP 응답을 받지 못한 경우다.
  case nonHTTPResponse
  /// 요청에 실패했을 때 받은 HTTP 상태 코드다.
  case httpStatus(Int)
}

/// 앱이 사용하는 API Gateway의 공통 주소다.
nonisolated enum RoutusAPI {
  /// 배포 환경이 바뀌면 이 주소에서 검색과 상세 요청의 기준을 함께 변경한다.
  static let baseURL = URL(string: "https://7hdugz4nfe.execute-api.ap-southeast-2.amazonaws.com")
}

/// 일반·주변·조건 검색을 같은 서버에 전송한다.
struct URLSessionPlaceSearchService {
  /// 잘못된 주소는 저장하지 않고 검색 시 설정 오류를 전달한다.
  private let endpoint: URL?
  /// 장소 검색과 추천 상세가 공유하는 전송 세션이다.
  private let session: URLSession

  /// 앱 공통 주소 또는 검사에서 주입한 주소로 검색 서비스를 만든다.
  ///
  /// - Parameters:
  ///   - endpoint: 배포 경로를 포함한 HTTPS 검색 주소다.
  ///   - session: 실제 통신 또는 모의 응답을 제공하는 세션이다.
  init(
    endpoint: URL? = RoutusAPI.baseURL?.appendingPathComponent("places/search"),
    session: URLSession = .shared
  ) {
    self.session = session
    guard
      let endpoint,
      endpoint.scheme?.lowercased() == "https",
      let host = endpoint.host,
      !host.isEmpty,
      endpoint.user == nil,
      endpoint.password == nil,
      endpoint.query == nil,
      endpoint.fragment == nil,
      endpoint.pathComponents.suffix(2) == ["places", "search"]
    else {
      self.endpoint = nil
      return
    }

    self.endpoint = endpoint
  }
}

/// 앱의 장소 검색과 추천 상세 요청을 처리한다.
extension URLSessionPlaceSearchService: PlaceSearchService {
  /// 검색과 같은 서버 경로와 세션을 사용해 상세 서비스를 구성한다.
  var recommendationDetailService: (any RecommendationDetailService)? {
    guard
      let endpoint = self.endpoint
    else {
      return nil
    }

    return URLSessionRecommendationDetailService(searchEndpoint: endpoint, session: self.session)
  }

  /// 검색 조건을 전송하고 서버 순서대로 결과를 읽는다.
  ///
  /// - Parameter request: 현재 검색 조건과 기준점.
  /// - Returns: 장소 목록과 추천·도보 상태.
  /// - Throws: 전송, HTTP 응답 또는 본문 검증에 실패하면 발생한다.
  func search(_ request: PlaceSearchRequest) async throws -> PlaceSearchResponse {
    guard
      let endpoint = self.endpoint
    else {
      throw PlaceSearchError.endpointUnavailable
    }

    /// 요청 시각은 시간대가 있는 ISO 8601 문자열로 전송한다.
    let encoder = JSONEncoder()
    encoder.dateEncodingStrategy = .iso8601
    /// 세 검색 모드에서 공유하는 HTTP 요청이다.
    var urlRequest = URLRequest(url: endpoint)
    urlRequest.httpMethod = "POST"
    urlRequest.setValue("application/json", forHTTPHeaderField: "Content-Type")
    /// 신규 조건 요청 여부를 응답 검증에도 사용한다.
    let body = SearchBody(request)
    try body.recommendationPreferences?.validateActivityRequest()
    urlRequest.httpBody = try encoder.encode(body)

    /// 서버가 보낸 원본 본문과 응답 정보다.
    let (data, response) = try await self.session.data(for: urlRequest)

    /// 검색 API의 HTTP 상태를 확인한다.
    guard
      let httpResponse = response as? HTTPURLResponse
    else {
      throw PlaceSearchError.nonHTTPResponse
    }

    return try PlaceSearchResponse.decode(
      status: httpResponse.statusCode,
      data: data,
      requiresActivity: body.recommendationPreferences?.availableMinutes != nil
    )
  }
}

/// 기존 시간 코드와 분 단위 검색을 구분한다.
private extension RecommendationPreferences {
  /// 신규 전용 필드가 있을 때만 시간과 기기 선호의 전송 조건을 확인한다.
  ///
  /// - Throws: 분과 마감이 불완전하거나 구형 시간 혼용, 선호 개수 초과 시 발생한다.
  func validateActivityRequest() throws {
    guard
      self.availableMinutes != nil || self.deadline != nil || self.preferIndoor != nil
        || self.preferredActivityTypes != nil || self.includedPlaceIDs != nil
        || self.excludedPlaceIDs != nil
    else {
      return
    }
    guard
      self.availableTime == nil,
      self.deadline != nil,
      let minutes = self.availableMinutes,
      (5...180).contains(minutes),
      minutes.isMultiple(of: 5),
      (self.preferredActivityTypes?.count ?? 0) <= 2
    else {
      throw PlaceSearchError.invalidRequest
    }
  }
}

/// 공통 사례와 실제 서버 응답에 동일한 변환 규칙을 적용한다.
extension PlaceSearchResponse {
  /// HTTP 상태와 본문을 앱의 검색 결과로 변환한다.
  ///
  /// - Parameters:
  ///   - status: HTTP 상태 코드.
  ///   - data: 검색 응답의 JSON 본문.
  ///   - requiresActivity: 신규 조건 검색의 활동 검증을 적용할지 여부.
  /// - Returns: 순서와 독립적인 두 상태를 보존한 응답.
  /// - Throws: HTTP 오류나 잘못된 추천 데이터가 있으면 발생한다.
  static func decode(status: Int, data: Data, requiresActivity: Bool) throws -> Self {
    /// 서버에서 받은 시각만 ISO 8601로 읽고 기기 저장 형식은 별도로 유지한다.
    let decoder = JSONDecoder()
    decoder.dateDecodingStrategy = .iso8601
    guard
      (200..<300).contains(status)
    else {
      /// 같은 503 상태라도 도보와 장소 자료 오류는 복구 방법이 다르다.
      let failure = try? decoder.decode(SearchErrorPayload.self, from: data)
      switch (status, failure?.error.code) {
      case (400, "invalid_request"): throw PlaceSearchError.invalidRequest
      case (503, "walking_route_unavailable"): throw PlaceSearchError.walkingRouteUnavailable
      case (503, "place_data_unavailable"): throw PlaceSearchError.placeDataUnavailable
      default: throw PlaceSearchError.httpStatus(status)
      }
    }

    /// 성공 응답에서 상태 키가 생략되면 일반 결과로 처리한다.
    let decoded = try decoder.decode(SearchPayload.self, from: data)
    /// 조건 기준 추천에는 이유가 없어도 된다.
    let unavailable = decoded.recommendationStatus == "unavailable"
    if requiresActivity {
      guard
        decoded.places.count <= 10,
        Set(decoded.places.map(\.id)).count == decoded.places.count
      else {
        throw PlaceSearchError.invalidRecommendation
      }

      for (index, place) in decoded.places.enumerated() {
        guard
          let activity = place.recommendation,
          activity.isValid(rank: index + 1, requiresReason: !unavailable)
        else {
          throw PlaceSearchError.invalidRecommendation
        }
      }
    }
    return PlaceSearchResponse(
      places: decoded.places.map(\.place),
      recommendationUnavailable: unavailable,
      walkingEvaluationIncomplete: decoded.searchStatus == "walking_evaluation_incomplete",
      detailContext: decoded.detailContext
    )
  }
}

/// 이전 즐겨찾기에는 적용하지 않는 신규 응답 검증이다.
private extension Recommendation {
  /// 활동 식별자와 시간·순위가 표시 가능한 값인지 확인한다.
  ///
  /// - Parameters:
  ///   - rank: 배열 순서에서 기대하는 순위.
  ///   - requiresReason: AI가 생성한 이유가 필수인지 여부.
  /// - Returns: 필수 정보가 있고 도보와 현장 시간의 합이 맞으면 참이다.
  func isValid(rank: Int, requiresReason: Bool) -> Bool {
    guard
      self.rank == rank,
      self.activityID?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false,
      self.activityType?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false,
      !self.activityName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
      let walking = self.walkingDurationSeconds,
      walking >= 0,
      let duration = self.estimatedDurationSeconds,
      duration > 0,
      let total = self.totalDurationSeconds,
      total >= duration,
      total - duration == walking,
      self.calculatedAt != nil,
      self.latestArrivalAt != nil,
      let verified = self.hoursVerified,
      !verified || self.earliestArrivalAt != nil,
      (self.estimatedCostKRWPerPerson ?? 0) >= 0
    else {
      return false
    }

    return !requiresReason
      || self.reason?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false
  }
}

/// 장소 검색 요청을 서버에 보낼 형식으로 담는다.
private struct SearchBody: Encodable {
  /// 서버가 적용할 검색 방식이다.
  let mode: PlaceSearchMode
  /// 검색의 기준 좌표다.
  let center: Coordinate
  /// 사용자가 입력한 검색어다.
  let keyword: String?
  /// 거리와 예산을 제한하는 검색 조건이다.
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
  /// 손상된 상세 정보는 기본 목록의 표시를 막지 않는다.
  let detailContext: RecommendationDetailContext?

  /// 목록 필드는 기존 규칙으로 읽고 상세 요청에 필요한 두 문자열만 별도로 확인한다.
  ///
  /// - Parameter decoder: 검색 응답의 최상위 디코더다.
  /// - Throws: 장소 목록이나 상태 필드 형식이 잘못되면 발생한다.
  init(from decoder: Decoder) throws {
    /// 응답의 필드 이름이다.
    enum Keys: CodingKey {
      /// 서버 순서의 장소 목록이다.
      case places
      /// 추천 생성 상태다.
      case recommendationStatus
      /// 도보 평가 상태다.
      case searchStatus
      /// 선택적으로 발급한 상세 요청 정보다.
      case detailContext
    }
    /// 목록과 상세 정보가 함께 들어 있는 응답이다.
    let values = try decoder.container(keyedBy: Keys.self)
    self.places = try values.decode([PlacePayload].self, forKey: .places)
    self.recommendationStatus = try values.decodeIfPresent(
      String.self,
      forKey: .recommendationStatus
    )
    self.searchStatus = try values.decodeIfPresent(String.self, forKey: .searchStatus)
    if let context = try? values.decode(RecommendationDetailContext.self, forKey: .detailContext),
      !context.summary.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
      !context.signature.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
      self.detailContext = context
    } else {
      self.detailContext = nil
    }
  }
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

/// 서버가 반환한 장소 한 곳의 정보다.
private struct PlacePayload: Decodable {
  /// 장소의 고유 식별자다.
  let id: String
  /// 화면에 표시할 장소 이름이다.
  let name: String
  /// 장소의 업종 또는 분류다.
  let category: String
  /// 장소의 위도이며 단위는 도다.
  let latitude: Double
  /// 장소의 경도이며 단위는 도다.
  let longitude: Double
  /// 검색 기준점에서 장소까지의 거리이며 단위는 미터다.
  let distanceMeters: Int?
  /// 장소의 주소와 영업 정보 등 상세 정보다.
  let details: PlaceDetails?
  /// 장소에서 할 수 있는 추천 활동이다.
  let recommendation: Recommendation?

  /// 서버 응답을 앱에서 쓰는 장소로 변환한 값이다.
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
