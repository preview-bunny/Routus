import Foundation

/// 요청 내용과 키를 포함하지 않는 지도 설정 오류다.
nonisolated enum MapConfigurationError: Error, Equatable {
  /// 개발용 토큰 또는 앱 식별자가 잘못됐다.
  case invalidCredentials
  /// 인증 또는 플랫폼 검증이 거부됐다.
  case accessDenied(Int)
  /// 서버가 요청을 처리하지 못했다.
  case http(Int)
  /// 통신에 실패했다.
  case network
  /// 설정 응답이 요청 버전 또는 계약과 일치하지 않는다.
  case invalidResponse
  /// Keychain에서 값을 읽거나 변경하지 못했다.
  case storage
}

/// 요청과 캐시 조회 전에 검사한 개발용 인증 정보다.
nonisolated struct MapCredentials: Sendable {
  /// 인증 헤더와 전용 Keychain 항목에만 사용할 원문이다.
  let token: String
  /// 캐시와 API 요청에 공통으로 적용할 앱 식별자다.
  let bundleID: String

  /// 헤더에 들어갈 수 없는 문자와 잘못된 설정을 거부한다.
  ///
  /// - Parameters:
  ///   - token: 개인 Scheme 또는 Keychain에서 읽은 개발자 토큰이다.
  ///   - bundleID: 실행 중인 앱 식별자다.
  /// - Throws: 값이 없거나 허용된 형식이 아니면 발생한다.
  init(token: String?, bundleID: String?) throws {
    guard
      let token,
      token.utf8.count == 43,
      token.range(of: #"\A[A-Za-z0-9_-]+\z"#, options: .regularExpression) != nil,
      let bundleID,
      Self.isValidBundleID(bundleID)
    else {
      throw MapConfigurationError.invalidCredentials
    }

    self.token = token
    self.bundleID = bundleID
  }

  /// 저장소 이름과 요청에 사용할 앱 식별자를 검사한다.
  ///
  /// - Parameter bundleID: 실행 중인 앱 식별자다.
  /// - Returns: 허용된 문자로 구성된 식별자이면 참이다.
  static func isValidBundleID(_ bundleID: String) -> Bool {
    return bundleID.range(of: #"\A[A-Za-z0-9.-]+\z"#, options: .regularExpression) != nil
  }
}

/// 개발용 설정을 조회할 때 본문에 넣는 앱 정보다.
nonisolated private struct MapConfigurationRequest: Encodable {
  /// 서버에서 허용하는 운영체제다.
  let platform = "ios"
  /// 실행 중인 앱의 번들 식별자다.
  let bundleID: String
  /// 재사용할 수 있는 키가 없으면 생략한다.
  let currentVersion: Int?
}

/// 서버의 버전 확인 결과다.
nonisolated struct MapConfigurationResponse: Decodable, Sendable {
  /// 현재 서버 설정 버전이다.
  let version: Int
  /// 기존 키를 교체해야 하는지 나타낸다.
  let updated: Bool
  /// 다음 확인까지의 초 단위 간격이다.
  let refreshAfterSeconds: Int
  /// 최초 또는 버전 변경 시에만 전달되는 지도 키다.
  let nativeAppKey: String?

  /// 서버와 동일한 출력 가능 ASCII 문자 범위를 검사한다.
  ///
  /// - Parameter key: 수신하거나 읽은 키다.
  /// - Returns: 공백 없이 한 글자 이상이면 참이다.
  static func isValidKey(_ key: String) -> Bool {
    return !key.isEmpty && key.utf8.allSatisfy { (33...126).contains($0) }
  }
}

/// 인증 요청의 리디렉션을 거부한다.
nonisolated private final class MapRedirectPolicy: NSObject {}

/// 지도 설정 요청이 다른 주소로 전달되는 것을 막는다.
nonisolated extension MapRedirectPolicy: URLSessionTaskDelegate {
  /// 이동 응답을 그대로 호출자에게 돌려준다.
  ///
  /// - Parameters:
  ///   - session: 요청을 수행하는 세션이다.
  ///   - task: 현재 전송 작업이다.
  ///   - response: 이동을 지시한 응답이다.
  ///   - request: 서버가 제안한 새 요청이다.
  ///   - completionHandler: 이동 여부를 결정하는 콜백이다.
  func urlSession(
    _ session: URLSession,
    task: URLSessionTask,
    willPerformHTTPRedirection response: HTTPURLResponse,
    newRequest request: URLRequest,
    completionHandler: @escaping @Sendable (URLRequest?) -> Void
  ) {
    completionHandler(nil)
  }
}

/// 검색 서비스와 분리된 고정 HTTPS 주소로만 지도 설정을 요청한다.
nonisolated struct MapConfigurationClient: Sendable {
  /// 개발자 토큰과 응답을 디스크 캐시 및 쿠키에 남기지 않는다.
  private static let session: URLSession = {
    /// 이 서비스에서만 사용하는 임시 세션 구성이다.
    let configuration = URLSessionConfiguration.ephemeral
    configuration.urlCache = nil
    configuration.httpCookieStorage = nil
    configuration.urlCredentialStorage = nil
    configuration.timeoutIntervalForResource = 10
    return URLSession(configuration: configuration)
  }()

  /// 전송 계층을 테스트에서 대체한다.
  private let session: URLSession

  /// 지도 설정 전용 클라이언트를 만든다.
  ///
  /// - Parameter session: 네트워크 없는 검사를 위한 대체 세션이다.
  init(session: URLSession? = nil) {
    self.session = session ?? Self.session
  }

  /// 현재 버전과 응답의 일관성을 확인한다.
  ///
  /// - Parameters:
  ///   - credentials: 검증된 개발용 토큰과 앱 식별자다.
  ///   - version: 현재 저장된 키의 버전이다.
  /// - Returns: 검증을 통과한 서버 응답이다.
  /// - Throws: 통신 실패, 요청 취소, 인증 거절 또는 응답 오류가 발생한다.
  func fetch(
    credentials: MapCredentials,
    version: Int?
  ) async throws -> MapConfigurationResponse {
    try Task.checkCancellation()

    guard
      let url = URL(
        string: "https://4cozzav08e.execute-api.ap-southeast-2.amazonaws.com/dev/config/map"
      )
    else {
      throw MapConfigurationError.network
    }

    /// 인증 정보는 헤더로만 전달한다.
    var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData)
    request.httpMethod = "POST"
    request.setValue("Bearer " + credentials.token, forHTTPHeaderField: "Authorization")
    request.setValue("application/json", forHTTPHeaderField: "Content-Type")
    request.httpBody = try JSONEncoder().encode(
      MapConfigurationRequest(bundleID: credentials.bundleID, currentVersion: version)
    )

    /// 오류 본문을 호출자에게 전달하지 않는다.
    let result: (Data, URLResponse)

    do {
      result = try await self.session.data(for: request, delegate: MapRedirectPolicy())
    } catch let error as URLError where error.code == .cancelled {
      throw CancellationError()
    } catch {
      try Task.checkCancellation()

      throw MapConfigurationError.network
    }

    try Task.checkCancellation()

    guard
      let http = result.1 as? HTTPURLResponse
    else {
      throw MapConfigurationError.invalidResponse
    }

    switch http.statusCode {
    case 401, 403: throw MapConfigurationError.accessDenied(http.statusCode)
    case 200: break
    default: throw MapConfigurationError.http(http.statusCode)
    }

    guard
      let value = try? JSONDecoder().decode(MapConfigurationResponse.self, from: result.0),
      (1...999_999_999).contains(value.version),
      (1...999_999_999).contains(value.refreshAfterSeconds),
      value.updated == (value.version != version),
      value.updated == (value.nativeAppKey != nil),
      value.nativeAppKey.map(MapConfigurationResponse.isValidKey) ?? true
    else {
      throw MapConfigurationError.invalidResponse
    }

    return value
  }
}
