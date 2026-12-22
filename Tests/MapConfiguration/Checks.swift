import Foundation
import Synchronization

/// 대기 중인 가상 응답과 관찰한 요청을 한 곳에 기록한다.
nonisolated private struct Scenario: Sendable {
  /// 상태 코드와 JSON 응답 목록이다. 0은 통신 실패다.
  var replies: [(Int, String)] = []
  /// 요청 본문과 헤더 확인에 사용할 전송 내역이다.
  var requests: [URLRequest] = []
}

/// 모든 URL 요청을 가로채 실제 AWS 전송을 방지한다.
nonisolated private final class Stub: URLProtocol, @unchecked Sendable {
  /// 백그라운드 전송과 검사 사이의 접근을 직렬화한다.
  static let state = Mutex(Scenario())

  /// 모든 요청을 검사 대상으로 선택한다.
  ///
  /// - Parameter request: 전송 예정 요청이다.
  /// - Returns: 항상 참이다.
  override class func canInit(with request: URLRequest) -> Bool { return true }

  /// 요청을 변경하지 않는다.
  ///
  /// - Parameter request: 원래 요청이다.
  /// - Returns: 동일한 요청이다.
  override class func canonicalRequest(for request: URLRequest) -> URLRequest {
    return request
  }

  /// 등록한 응답 한 건을 전달한다.
  override func startLoading() {
    /// URLSession이 스트림으로 전환한 본문도 검사할 수 있게 복사한다.
    var captured = self.request
    if let stream = captured.httpBodyStream {
      stream.open()
      defer { stream.close() }
      /// 모의 요청에서 읽은 본문이다.
      var data = Data()
      /// 요청 본문을 나누어 읽는 버퍼다.
      var bytes = [UInt8](repeating: 0, count: 512)
      while true {
        /// 이번에 읽은 바이트 수다.
        let count = stream.read(&bytes, maxLength: bytes.count)
        precondition(count >= 0)
        if count == 0 {
          break
        }
        data.append(contentsOf: bytes.prefix(count))
      }
      captured.httpBody = data
    }

    /// 예상하지 않은 추가 요청은 즉시 실패시킨다.
    let (status, body) = Self.state.withLock { state in
      state.requests.append(captured)
      precondition(!state.replies.isEmpty, "예상하지 않은 요청")
      return state.replies.removeFirst()
    }

    if status == 0 {
      self.client?.urlProtocol(self, didFailWithError: URLError(.notConnectedToInternet))
      return
    }

    /// 테스트 응답은 저장하지 않는다.
    let response = HTTPURLResponse(
      url: self.request.url!,
      statusCode: status,
      httpVersion: nil,
      headerFields: nil
    )!

    self.client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
    self.client?.urlProtocol(self, didLoad: Data(body.utf8))
    self.client?.urlProtocolDidFinishLoading(self)
  }

  /// 동기 응답이라 정리할 작업이 없다.
  override func stopLoading() {}
}

/// 읽기와 저장, 삭제 실패를 재현한다.
nonisolated private final class Storage {
  /// 테스트 전용 Keychain 대역이다.
  let item = Mutex<Data?>(nil)
  /// 설정 원문과 분리한 토큰 전용 항목이다.
  let credential = Mutex<Data?>(nil)
  /// 실패를 주입할 연산이다.
  let failure = Mutex("")
}

/// 실제 키체인에 접근하지 않고 저장과 오류를 재현한다.
nonisolated extension Storage: SecureDataStore {
  /// 현재 값을 반환한다.
  ///
  /// - Parameter key: 항목 이름이다.
  /// - Returns: 저장된 데이터다.
  /// - Throws: 읽기 실패를 지정한 경우 발생한다.
  func data(forKey key: String) throws -> Data? {
    if self.failure.withLock({ $0 }) == "read" {
      throw KeychainError.invalidResponse
    }
    if key == "developer-token.v1" {
      return self.credential.withLock { $0 }
    }
    precondition(key == "configuration.v1")
    return self.item.withLock { $0 }
  }

  /// 저장값을 갱신한다.
  ///
  /// - Parameters:
  ///   - data: 설정 데이터다.
  ///   - key: 항목 이름이다.
  /// - Throws: 쓰기 실패를 지정한 경우 발생한다.
  func save(_ data: Data, forKey key: String) throws {
    if self.failure.withLock({ $0 }) == "save" {
      throw KeychainError.invalidResponse
    }
    if key == "developer-token.v1" {
      if self.failure.withLock({ $0 }) == "saveToken" {
        throw KeychainError.invalidResponse
      }
      self.credential.withLock { $0 = data }
      return
    }
    precondition(key == "configuration.v1")
    self.item.withLock { $0 = data }
  }

  /// 인증 거절 시 저장값을 지운다.
  ///
  /// - Parameter key: 항목 이름이다.
  /// - Throws: 삭제 실패를 지정한 경우 발생한다.
  func remove(forKey key: String) throws {
    if self.failure.withLock({ $0 }) == "remove" {
      throw KeychainError.invalidResponse
    }
    if key == "developer-token.v1" {
      self.credential.withLock { $0 = nil }
      return
    }
    precondition(key == "configuration.v1")
    self.item.withLock { $0 = nil }
  }
}

/// 한 그룹에서 같은 저장소를 공유해 재실행과 갱신을 재현한다.
@main
private enum Checks {
  /// 실제 토큰과 관계없는 검사 문자열이다.
  static let token = String(repeating: "A", count: 43)
  /// 최초 저장에 사용할 응답이다.
  static let first = """
    {"version":1,"updated":true,"refreshAfterSeconds":86400,"nativeAppKey":"sample"}
    """
  /// 동일한 버전에서 확인 주기만 짧아진 응답이다.
  static let same = """
    {"version":1,"updated":false,"refreshAfterSeconds":10}
    """
  /// 교체된 키와 버전이다.
  static let changed = """
    {"version":2,"updated":true,"refreshAfterSeconds":86400,"nativeAppKey":"new"}
    """
  /// 현재 시각을 초 단위로 이동한다.
  nonisolated static let clock = Mutex(0)

  /// 요청 목록을 초기화하고 응답을 지정한다.
  ///
  /// - Parameter replies: 순서대로 반환할 가상 응답이다.
  static func prepare(_ replies: [(Int, String)]) {
    Stub.state.withLock { $0 = Scenario(replies: replies) }
  }

  /// 외부 통신을 차단한 세션을 연결한다.
  ///
  /// - Parameters:
  ///   - store: 재실행 시 공유할 저장소다.
  ///   - token: 현재 개발자 토큰이다.
  ///   - bundle: 앱 식별자다.
  /// - Returns: 검사 대상 서비스다.
  static func service(
    _ store: Storage,
    token: String? = token,
    bundle: String = "example.app"
  ) -> MapConfigurationService {
    /// 네트워크 전송을 대체할 세션 설정이다.
    let config = URLSessionConfiguration.ephemeral
    config.protocolClasses = [Stub.self]
    return try! MapConfigurationService(
      bundleID: bundle,
      schemeToken: token,
      store: store,
      client: MapConfigurationClient(session: URLSession(configuration: config)),
      now: { Date(timeIntervalSince1970: Double(Self.clock.withLock { $0 })) }
    )
  }

  /// 기대한 오류 외에는 검사를 중단한다.
  ///
  /// - Parameters:
  ///   - error: 예상한 서비스 오류다.
  ///   - service: 검사할 서비스다.
  /// - Throws: 예상하지 않은 오류가 발생하면 전달한다.
  static func expect(
    _ error: MapConfigurationError,
    _ service: MapConfigurationService
  ) async throws {
    do {
      _ = try await service.nativeAppKey()

      fatalError("오류가 반환되지 않음")
    } catch let actual as MapConfigurationError {
      precondition(actual == error)
    }
  }

  /// 입력, 전송, 재사용, 오류 및 동시 접근을 검사한다.
  ///
  /// - Throws: 예상하지 않은 오류가 발생하면 검사를 중단한다.
  static func main() async throws {
    // 두 빌드 모두 서비스 생성 함수를 제공해야 한다. 실제 환경 변수는 읽지 않는다.
    _ = MapConfigurationService.development
    for bad in [nil, "", "short", String(Self.token.dropLast()) + "\n"] {
      precondition((try? MapCredentials(token: bad, bundleID: "app")) == nil)
    }
    precondition((try? MapCredentials(token: Self.token, bundleID: nil)) == nil)
    print("PASS 1. 토큰과 번들 사전 검사")

    /// 같은 저장소를 두 서비스가 순차적으로 이용한다.
    let store = Storage()
    Self.prepare([(200, Self.first), (200, Self.same), (200, Self.changed)])

    /// 첫 요청에서 키를 수신한다.
    let first = try await Self.service(store).nativeAppKey()

    precondition(first == "sample")
    /// 관찰한 첫 요청이다.
    let sent = Stub.state.withLock { $0.requests[0] }
    precondition(sent.httpMethod == "POST")
    precondition(sent.url?.scheme == "https" && sent.url?.path == "/dev/config/map")
    precondition(sent.url?.host == "4cozzav08e.execute-api.ap-southeast-2.amazonaws.com")
    precondition(sent.url?.query == nil)
    precondition(sent.value(forHTTPHeaderField: "Authorization") == "Bearer " + Self.token)
    /// 토큰과 초기 버전이 본문에 포함되지 않아야 한다.
    let body = try JSONDecoder().decode([String: String].self, from: sent.httpBody!)
    precondition(body == ["platform": "ios", "bundleID": "example.app"])
    precondition(store.item.withLock { $0!.range(of: Data(Self.token.utf8)) == nil })
    print("PASS 2. 최초 요청과 설정 캐시 내 토큰 원문 저장 방지")

    /// 재실행 후 갱신 시각 직전까지 서버를 호출하지 않는다.
    let restarted = Self.service(store)
    Self.clock.withLock { $0 = 86_399 }

    /// 저장된 키를 재사용한 결과다.
    let cached = try await restarted.nativeAppKey()

    precondition(cached == first && Stub.state.withLock { $0.requests.count } == 1)
    print("PASS 3. 재실행과 24시간 직전 재사용")

    for (seconds, expected) in [(86400, "sample"), (86409, "sample"), (86410, "new")] {
      Self.clock.withLock { $0 = seconds }

      /// 서버가 변경한 확인 주기를 적용한 결과다.
      let value = try await restarted.nativeAppKey()

      precondition(value == expected)
    }
    /// 갱신 요청 본문이다.
    let requests = Stub.state.withLock { $0.requests }
    precondition(requests.count == 3)
    for request in requests.dropFirst() {
      /// 갱신 전 보관 버전을 전달했는지 검사한다.
      let json = try JSONSerialization.jsonObject(with: request.httpBody!) as! [String: Any]
      precondition(json["currentVersion"] as? Int == 1)
    }
    print("PASS 4. 갱신 경계와 동일 버전 유지 및 키 교체")

    Self.prepare([(200, Self.first), (200, Self.first), (200, Self.first)])
    /// 토큰과 번들 변경을 한 번에 하나씩 검사한다.
    let other = String(repeating: "B", count: 43)

    _ = try await Self.service(store, token: other).nativeAppKey()

    _ = try await Self.service(store, token: other, bundle: "other").nativeAppKey()

    store.item.withLock { $0 = Data("broken".utf8) }

    _ = try await restarted.nativeAppKey()

    /// 유효한 키가 없으면 현재 버전을 전달하지 않는다.
    let fresh = Stub.state.withLock { $0.requests }
    precondition(fresh.count == 3)
    for request in fresh {
      /// 각 최초 조회에 전달된 입력값이다.
      let fields = try JSONDecoder().decode([String: String].self, from: request.httpBody!)
      precondition(fields["currentVersion"] == nil)
    }
    print("PASS 5. 인증 정보 교체와 손상된 저장값 복구")

    for status in [401, 403] {
      Self.prepare([(status, "{}"), (200, Self.first)])
      Self.clock.withLock { $0 -= 1 }

      try await Self.expect(.accessDenied(status), restarted)

      precondition(store.item.withLock { $0 == nil })

      _ = try await restarted.nativeAppKey()
    }
    print("PASS 6. 시간 역행과 인증 거절 시 삭제 및 재인증")

    Self.clock.withLock { $0 += 86400 }
    Self.prepare([(0, ""), (429, "{}"), (503, "{}"), (200, Self.same)])

    try await Self.expect(.network, restarted)

    try await Self.expect(.http(429), restarted)

    try await Self.expect(.http(503), restarted)

    _ = try await restarted.nativeAppKey()

    print("PASS 7. 통신 실패와 호출 제한 및 서버 오류 후 재시도")

    for bad in ["{}", Self.same, Self.first.replacingOccurrences(of: "sample", with: " "),
      Self.first.replacingOccurrences(of: "86400", with: "0")] {
      Self.prepare([(200, bad)])

      try await Self.expect(.invalidResponse, Self.service(Storage()))
    }
    Self.clock.withLock { $0 += 10 }
    Self.prepare([(200, Self.first), (200, Self.same.replacingOccurrences(of: "1,", with: "2,"))])

    try await Self.expect(.invalidResponse, restarted)

    try await Self.expect(.invalidResponse, restarted)

    print("PASS 8. 잘못된 응답과 버전 불일치 거부")

    Self.prepare([(200, Self.changed), (401, "{}")])
    for operation in ["read", "save", "remove"] {
      store.failure.withLock { $0 = operation }

      try await Self.expect(.storage, restarted)
    }
    precondition(Stub.state.withLock { $0.replies.isEmpty })
    print("PASS 9. 저장소 읽기·쓰기·삭제 오류")

    Self.prepare([(200, Self.first)])
    /// 저장 전 여러 호출이 같은 요청을 공유한다.
    let shared = Self.service(Storage())
    try await withThrowingTaskGroup(of: String.self) { group in
      for _ in 0..<20 {
        group.addTask { try await shared.nativeAppKey() }
      }
      for try await result in group {
        precondition(result == "sample")
      }
    }
    precondition(Stub.state.withLock { $0.requests.count } == 1)
    print("PASS 10. 동시 호출 20건에 요청 한 번")

    try await Self.checkRegistration()

    try await Self.checkBootstrap()
  }

  /// 각 서비스 재생성으로 개인 스킴 실행과 홈 화면 실행을 번갈아 재현한다.
  ///
  /// - Throws: 등록이나 갱신 결과가 예상과 다를 때 발생한다.
  static func checkRegistration() async throws {
    /// 실제 Keychain을 사용하지 않고 실행 간 두 항목을 유지한다.
    let store = Storage()
    Self.prepare([])

    try await Self.expect(.invalidCredentials, Self.service(store, token: nil))

    Self.prepare([(0, ""), (200, "{}"), (200, Self.first)])
    /// 첫 등록에서는 정상 응답을 받기 전까지 토큰을 저장하지 않는다.
    let initial = Self.service(store)

    try await Self.expect(.network, initial)

    try await Self.expect(.invalidResponse, initial)

    precondition(store.credential.withLock { $0 == nil })

    _ = try await initial.nativeAppKey()

    precondition(store.credential.withLock { $0 == Data(Self.token.utf8) })
    print("PASS 11. 미등록 거절과 서버 확인 후 토큰 저장")

    Self.prepare([])

    /// 환경 변수가 없는 재실행은 인증을 마친 캐시를 사용한다.
    let direct = try await Self.service(store, token: nil).nativeAppKey()

    precondition(direct == "sample")
    for malformed in ["", "bad"] {
      /// 잘못된 입력을 저장된 다른 계정으로 대체하지 않는다.
      let rejected = try? MapConfigurationService(
        bundleID: "example.app",
        schemeToken: malformed,
        store: store
      )

      precondition(rejected == nil)
    }
    print("PASS 12. 직접 실행 시 캐시 재사용과 잘못된 명시 토큰 거부")

    /// 새 토큰의 일시적인 인증 실패가 기존 등록을 덮지 않아야 한다.
    let replacement = String(repeating: "B", count: 43)
    Self.prepare([(503, "{}"), (200, Self.changed)])

    try await Self.expect(.http(503), Self.service(store, token: replacement))

    /// 실패 후 직접 실행하면 마지막으로 인증된 설정을 사용한다.
    let original = try await Self.service(store, token: nil).nativeAppKey()

    precondition(original == "sample")

    _ = try await Self.service(store, token: replacement).nativeAppKey()

    precondition(store.credential.withLock { $0 == Data(replacement.utf8) })
    precondition(Stub.state.withLock { $0.requests.count == 2 })
    print("PASS 13. 교체 실패 시 기존 등록 유지와 정상 교체")

    Self.clock.withLock { $0 += 86400 }
    Self.prepare([(200, Self.first)])

    _ = try await Self.service(store, token: nil).nativeAppKey()

    /// 새 토큰과 마지막 설정 버전으로 갱신하는지 확인한다.
    let request = Stub.state.withLock { $0.requests[0] }
    precondition(request.value(forHTTPHeaderField: "Authorization") == "Bearer " + replacement)
    /// 요청 본문에는 보관 중인 버전이 포함된다.
    let fields = try JSONSerialization.jsonObject(with: request.httpBody!) as! [String: Any]
    precondition(fields["currentVersion"] as? Int == 2)
    print("PASS 14. 직접 실행 시 교체된 토큰으로 만료 설정 갱신")

    for status in [401, 403] {
      Self.clock.withLock { $0 += 86400 }
      Self.prepare([(status, "{}"), (200, Self.first)])

      try await Self.expect(.accessDenied(status), Self.service(store, token: nil))

      precondition(store.credential.withLock { $0 == nil })
      precondition(store.item.withLock { $0 == nil })

      try await Self.expect(.invalidCredentials, Self.service(store, token: nil))

      _ = try await Self.service(store).nativeAppKey()
    }
    print("PASS 15. 저장 토큰 거절 후 두 항목 삭제와 재등록")

    Self.prepare([])
    store.credential.withLock { $0 = Data([255]) }

    try await Self.expect(.invalidCredentials, Self.service(store, token: nil))

    precondition(store.credential.withLock { $0 == nil })
    precondition(store.item.withLock { $0 == nil })
    print("PASS 16. 손상된 토큰과 연결된 설정 삭제")

    Self.prepare([(200, Self.first)])
    store.failure.withLock { $0 = "saveToken" }

    try await Self.expect(.storage, Self.service(store))

    precondition(store.item.withLock { $0 == nil })

    try await Self.expect(.invalidCredentials, Self.service(store, token: nil))

    print("PASS 17. 토큰 쓰기 실패 시 불완전한 최초 등록 방지")
  }

  /// 실제 SDK 대신 초기화 횟수를 관찰해 앱 단위 실행과 실패 복구를 검사한다.
  ///
  /// - Throws: 예상하지 않은 초기화 오류를 전달한다.
  @MainActor
  static func checkBootstrap() async throws {
    /// 설정이 정상이어도 지도 수에 따라 중복 조회하지 않아야 한다.
    var loads = 0
    /// SDK에 전달된 가상 키 목록이다.
    var initialized: [String] = []

    /// 여러 화면에서 같은 초기화 작업을 기다리는 상황을 만든다.
    let shared = MapSDKBootstrapper(load: {
      loads += 1

      await Task.yield()

      return "sample"
    }, initialize: { initialized.append($0) })

    /// 상세 화면 하나가 닫혀도 나머지 지도는 초기화할 수 있다.
    let requests = (0..<20).map { _ in Task { try await shared.prepare() } }
    requests[0].cancel()

    do {
      try await requests[0].value

      fatalError("취소된 호출이 성공함")
    } catch is CancellationError {}

    for request in requests.dropFirst() {
      try await request.value
    }

    try await shared.prepare()

    precondition(loads == 1 && initialized == ["sample"])
    print("PASS 18. 동시 지도 준비와 개별 취소, SDK 초기화 한 번")

    /// 서비스가 처음 실패한 후 같은 인스턴스에서 다시 요청한다.
    let store = Storage()
    /// 첫 요청을 실패시키고 두 번째 요청은 성공시킬 설정 서비스다.
    let service = Self.service(store)
    Self.prepare([(0, ""), (200, Self.first)])
    initialized.removeAll()

    /// 실제 설정 서비스의 통신 실패를 모의 응답으로 유도한다.
    let retry = MapSDKBootstrapper(
      load: { try await service.nativeAppKey() },
      initialize: { initialized.append($0) }
    )

    do {
      try await retry.prepare()

      fatalError("통신 실패가 전달되지 않음")
    } catch MapConfigurationError.network {}

    precondition(initialized.isEmpty)

    try await retry.prepare()

    try await retry.prepare()

    precondition(initialized == ["sample"] && Stub.state.withLock { $0.requests.count == 2 })
    print("PASS 19. 설정 실패 후 재시도와 성공 이후 추가 요청 차단")

    /// 유효하지 않은 키를 초기화 함수로 전달하지 않는다.
    let invalid = MapSDKBootstrapper(load: { " " }, initialize: { _ in
      fatalError("유효하지 않은 키로 SDK 초기화")
    })

    do {
      try await invalid.prepare()

      fatalError("잘못된 키를 허용함")
    } catch MapConfigurationError.invalidResponse {}

    precondition(MapConfigurationError.accessDenied(401).mapMessage.contains("스킴"))
    precondition(MapConfigurationError.http(429).mapMessage.contains("잠시 후"))
    precondition(MapConfigurationError.network.mapMessage.contains("네트워크"))
    print("PASS 20. 잘못된 키 차단과 오류별 복구 안내")
  }
}
