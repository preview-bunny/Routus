import Foundation

/// 지역, 주소 및 경로 조회에 공통으로 사용하는 AWS 전송 계층이다.
nonisolated struct RoutusAPIClient: Sendable {
  /// 기존 오류 안내에 맞춰 변환할 서버 오류다.
  private struct Failure: Decodable {
    /// 사용자 입력이나 외부 API 본문이 없는 오류 정보다.
    struct Detail: Decodable {
      /// 오류 종류를 나타내는 서버 코드다.
      let code: String
    }

    /// 요청 실패의 원인이다.
    let error: Detail
  }

  /// 배포 단계를 포함한 API Gateway 기본 주소다.
  private let baseURL: URL?
  /// 실제 요청과 모의 요청에 사용하는 세션이다.
  private let session: URLSession

  /// 장소 검색과 동일한 서버를 기본으로 사용한다.
  ///
  /// - Parameters:
  ///   - baseURL: 배포 단계까지 포함한 HTTPS 주소다.
  ///   - session: 요청을 전송할 세션이다.
  init(baseURL: URL? = RoutusAPI.baseURL, session: URLSession = .shared) {
    self.baseURL = baseURL
    self.session = session
  }

  /// AWS에 JSON을 전송하고 기존 화면이 처리하는 오류로 변환한다.
  ///
  /// - Parameters:
  ///   - path: 기본 주소 뒤에 추가할 API 경로다.
  ///   - body: 전송할 입력값이다.
  /// - Returns: 해석한 서버 응답이다.
  /// - Throws: 요청 취소 시 취소 오류, 그 외 실패 시 서비스 오류가 발생한다.
  func post<Input: Encodable, Output: Decodable>(
    _ path: String,
    body: Input
  ) async throws -> Output {
    try Task.checkCancellation()

    guard
      let base = self.baseURL,
      base.scheme?.lowercased() == "https",
      let host = base.host,
      !host.isEmpty,
      base.user == nil,
      base.password == nil,
      base.query == nil,
      base.fragment == nil
    else {
      throw ServiceError.network
    }

    /// 주소 검색어와 좌표를 URL에 기록하지 않는 요청이다.
    var request = URLRequest(url: base.appendingPathComponent(path))
    request.httpMethod = "POST"
    request.setValue("application/json", forHTTPHeaderField: "Content-Type")
    request.httpBody = try JSONEncoder().encode(body)
    /// 서버가 반환한 원본 데이터와 응답이다.
    let result: (Data, URLResponse)

    do {
      result = try await self.session.data(for: request)
    } catch let error as URLError where error.code == .cancelled {
      throw CancellationError()
    } catch {
      try Task.checkCancellation()

      throw ServiceError.network
    }

    try Task.checkCancellation()

    guard
      let http = result.1 as? HTTPURLResponse
    else {
      throw ServiceError.network
    }

    /// 정상 응답과 오류 코드에 같은 JSON 해석기를 사용한다.
    let decoder = JSONDecoder()
    if http.statusCode == 429 {
      throw ServiceError.rateLimited
    }
    guard
      http.statusCode == 200
    else {
      switch try? decoder.decode(Failure.self, from: result.0).error.code {
      case "invalid_route_response": throw ServiceError.decoding
      case "no_route": throw ServiceError.noRoute
      case "route_too_far": throw ServiceError.routeTooFar
      case "unauthorized": throw ServiceError.unauthorized
      case "service_disabled": throw ServiceError.serviceDisabled
      default: throw ServiceError.server(statusCode: http.statusCode)
      }
    }
    guard
      let value = try? decoder.decode(Output.self, from: result.0)
    else {
      throw ServiceError.decoding
    }

    return value
  }
}
