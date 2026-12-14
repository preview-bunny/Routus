import Foundation

/// 카카오 REST API 호출과 오류 변환을 맡는 공통 클라이언트.
nonisolated struct KakaoHTTPClient: Sendable {
  static let baseURL = "https://dapi.kakao.com"

  private let session: URLSession
  private let apiKey: String

  init(session: URLSession = .shared, apiKey: String = KakaoAPIKey.restAPIKey) {
    self.session = session
    self.apiKey = apiKey
  }

  // MARK: Request

  /// 인증 헤더와 쿼리가 담긴 요청을 만든다.
  static func makeRequest(
    path: String,
    queryItems: [URLQueryItem],
    apiKey: String
  ) -> URLRequest? {
    guard var components = URLComponents(string: self.baseURL + path) else {
      return nil
    }
    components.queryItems = queryItems.isEmpty ? nil : queryItems
    guard let url = components.url else {
      return nil
    }
    var request = URLRequest(url: url)
    request.httpMethod = "GET"
    request.timeoutInterval = 10
    request.setValue("KakaoAK \(apiKey)", forHTTPHeaderField: "Authorization")
    return request
  }

  func data(path: String, queryItems: [URLQueryItem]) async throws -> Data {
    guard !self.apiKey.isEmpty,
          let request = Self.makeRequest(path: path, queryItems: queryItems, apiKey: self.apiKey)
    else {
      throw ServiceError.unauthorized
    }

    let data: Data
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

  func decode<T: Decodable>(
    _ type: T.Type,
    path: String,
    queryItems: [URLQueryItem]
  ) async throws -> T {
    let data = try await self.data(path: path, queryItems: queryItems)
    return try Self.decode(type, from: data)
  }

  // MARK: Response

  static func decode<T: Decodable>(_ type: T.Type, from data: Data) throws -> T {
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
      let message = String(data: body, encoding: .utf8) ?? ""
      throw message.contains("disabled") ? ServiceError.serviceDisabled : ServiceError.unauthorized
    case 429:
      throw ServiceError.rateLimited
    case 400:
      // 카카오는 할당량 초과를 400과 오류 코드 -10으로 전달한다.
      let error = try? JSONDecoder().decode(KakaoErrorBody.self, from: body)
      throw error?.code == -10 ? ServiceError.rateLimited : ServiceError.server(statusCode: 400)
    default:
      throw ServiceError.server(statusCode: statusCode)
    }
  }
}

nonisolated private struct KakaoErrorBody: Decodable {
  let code: Int?
}
