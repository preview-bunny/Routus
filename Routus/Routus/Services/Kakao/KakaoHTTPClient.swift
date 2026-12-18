import Foundation

/// 카카오 REST API 호출과 오류 변환을 맡는 공통 클라이언트.
nonisolated struct KakaoHTTPClient: Sendable {
  /// 카카오 REST API 기본 주소.
  static let baseURL = "https://dapi.kakao.com"

  /// 네트워크 요청을 보내는 세션.
  private let session: URLSession
  /// 인증 헤더에 쓰는 카카오 REST API 키.
  private let apiKey: String

  /// 네트워크 세션과 API 키로 클라이언트를 만든다.
  ///
  /// - Parameters:
  ///   - session: 요청을 보낼 URLSession.
  ///   - apiKey: 인증 헤더에 쓸 카카오 REST API 키.
  init(session: URLSession = .shared, apiKey: String = KakaoAPIKey.restAPIKey) {
    self.session = session
    self.apiKey = apiKey
  }

  // MARK: Request

  /// 자동차 경로에만 카카오모빌리티 서버를 사용하고 나머지는 카카오맵으로 보낸다.
  ///
  /// - Parameters:
  ///   - path: 호출할 API 경로다.
  ///   - queryItems: 요청에 전달할 검색 조건이다.
  ///   - apiKey: 인증 헤더에 사용할 REST API 키다.
  /// - Returns: 인증된 요청이며, 경로가 잘못되면 nil이다.
  static func makeRequest(
    path: String,
    queryItems: [URLQueryItem],
    apiKey: String
  ) -> URLRequest? {
    /// 서버 주소는 앱이 지원하는 두 호스트로 제한한다.
    let base = path == "/v1/directions" ? "https://apis-navi.kakaomobility.com" : self.baseURL
    guard path.hasPrefix("/"), var components = URLComponents(string: base + path) else {
      return nil
    }
    components.queryItems = queryItems.isEmpty ? nil : queryItems
    guard let url = components.url else {
      return nil
    }
    /// 인증 헤더를 포함한 HTTP 요청.
    var request = URLRequest(url: url)
    request.httpMethod = "GET"
    request.timeoutInterval = 10
    request.setValue("KakaoAK \(apiKey)", forHTTPHeaderField: "Authorization")
    return request
  }

  /// 인증 헤더와 함께 GET 요청을 보내고 응답 본문을 돌려준다.
  ///
  /// - Parameters:
  ///   - path: API 경로.
  ///   - queryItems: 쿼리 항목 목록.
  /// - Returns: 응답 본문 데이터.
  /// - Throws: 키가 없으면 `unauthorized`, 통신에 실패하면 `network`, 상태 코드가 실패면 해당 `ServiceError`.
  func data(path: String, queryItems: [URLQueryItem]) async throws -> Data {
    guard !self.apiKey.isEmpty,
          let request = Self.makeRequest(path: path, queryItems: queryItems, apiKey: self.apiKey)
    else {
      throw ServiceError.unauthorized
    }

    /// 응답 본문.
    let data: Data
    /// 서버 응답 정보.
    let response: URLResponse
    do {
      (data, response) = try await self.session.data(for: request)
    } catch is CancellationError {
      throw CancellationError()
    } catch let error as URLError where error.code == .cancelled {
      throw CancellationError()
    } catch {
      throw ServiceError.network
    }

    guard let httpResponse = response as? HTTPURLResponse else {
      throw ServiceError.network
    }
    try Self.validate(statusCode: httpResponse.statusCode, body: data)
    return data
  }

  /// GET 요청을 보내고 응답을 지정한 타입으로 해석한다.
  ///
  /// - Parameters:
  ///   - type: 찾을 뷰의 타입.
  ///   - path: API 경로.
  ///   - queryItems: 쿼리 항목 목록.
  /// - Returns: 해석한 응답 값.
  /// - Throws: 요청이 실패하거나 응답을 해석하지 못하면 `ServiceError`.
  func decode<T: Decodable>(
    _ type: T.Type,
    path: String,
    queryItems: [URLQueryItem]
  ) async throws -> T {
    /// 응답 본문 데이터.
    let data = try await self.data(path: path, queryItems: queryItems)
    return try Self.decode(type, from: data)
  }

  // MARK: Response

  /// snake_case JSON을 지정한 타입으로 해석한다.
  ///
  /// - Parameters:
  ///   - type: 찾을 뷰의 타입.
  ///   - data: 해석할 JSON 데이터.
  /// - Returns: 해석한 값.
  /// - Throws: 해석에 실패하면 `ServiceError.decoding`.
  static func decode<T: Decodable>(_ type: T.Type, from data: Data) throws -> T {
    /// snake_case 키를 camelCase로 바꾸는 JSON 디코더.
    let decoder = JSONDecoder()
    decoder.keyDecodingStrategy = .convertFromSnakeCase
    do {
      return try decoder.decode(type, from: data)
    } catch {
      throw ServiceError.decoding
    }
  }

  /// HTTP 상태 코드를 앱 오류로 바꾼다.
  static func validate(statusCode: Int, body: Data) throws {
    switch statusCode {
    case 200..<300:
      return
    case 401:
      throw ServiceError.unauthorized
    case 403:
      /// 오류 응답 본문의 문자열.
      let message = String(data: body, encoding: .utf8) ?? ""
      throw message.contains("disabled") ? ServiceError.serviceDisabled : ServiceError.unauthorized
    case 429:
      throw ServiceError.rateLimited
    case 400:
      // 카카오는 할당량 초과를 400과 오류 코드 -10으로 전달한다.
      /// 해석한 오류 본문. 해석에 실패하면 nil이다.
      let error = try? JSONDecoder().decode(KakaoErrorBody.self, from: body)
      throw error?.code == -10 ? ServiceError.rateLimited : ServiceError.server(statusCode: 400)
    default:
      throw ServiceError.server(statusCode: statusCode)
    }
  }
}

/// 카카오 API 오류 응답의 본문을 해석하는 모델.
nonisolated private struct KakaoErrorBody: Decodable {
  /// 카카오 오류 코드. 할당량 초과는 -10이다.
  let code: Int?
}
