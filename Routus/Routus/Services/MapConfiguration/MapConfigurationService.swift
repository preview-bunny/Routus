import CryptoKit
import Foundation

/// 키와 버전, 확인 시각을 하나의 Keychain 항목으로 갱신한다.
nonisolated private struct StoredMapConfiguration: Codable {
  /// 개발자 토큰과 번들 조합을 구별하는 검증값이다.
  let scope: Data
  /// SDK 초기화에 사용할 키다.
  let nativeAppKey: String
  /// 키에 대응하는 서버 설정 버전이다.
  let version: Int
  /// 마지막으로 서버가 사용을 허용한 시각이다.
  let checkedAt: Date
  /// 서버가 지정한 다음 조회까지의 간격(초)이다.
  let refreshAfterSeconds: Int

  /// 손상된 항목과 다른 개발자가 저장한 키를 제외한다.
  ///
  /// - Parameter scope: 현재 인증 정보의 검증값이다.
  /// - Returns: 재조회 시 현재 버전을 전달할 수 있으면 참이다.
  func matches(_ scope: Data) -> Bool {
    return self.scope == scope
      && MapConfigurationResponse.isValidKey(self.nativeAppKey)
      && (1...999_999_999).contains(self.version)
      && (1...86_400).contains(self.refreshAfterSeconds)
  }
}

/// 한 앱 실행 동안 같은 인스턴스를 공유해 동시 요청을 하나로 합친다.
actor MapConfigurationService {
  /// 개발자 토큰 원문은 메모리에서만 사용한다.
  private let credentials: MapCredentials
  /// 다른 토큰이나 번들로 받은 키의 재사용을 방지한다.
  private let scope: Data
  /// 공통 Keychain 저장소다.
  private let store: any SecureDataStore
  /// 고정된 지도 설정 API를 호출한다.
  private let client: MapConfigurationClient
  /// 테스트에서 갱신 경계를 제어할 수 있는 시계다.
  private let now: @Sendable () -> Date
  /// 이 기능에서만 사용하는 항목 이름이다.
  private let account = "configuration.v1"
  /// 동시 호출자가 함께 기다리는 작업이다.
  private var pending: Task<String, Error>?

  #if DEBUG
  /// 개인 Scheme의 토큰과 앱 번들 식별자로 개발용 서비스를 구성한다.
  ///
  /// - Returns: 지도 초기화 전에 사용할 서비스다.
  /// - Throws: 토큰 또는 식별자가 없거나 형식이 잘못되면 발생한다.
  static func development() throws -> MapConfigurationService {
    /// Release 빌드에서는 Scheme의 토큰을 읽지 않는다.
    let credentials = try MapCredentials(
      token: ProcessInfo.processInfo.environment["ROUTUS_MAP_DEV_TOKEN"],
      bundleID: Bundle.main.bundleIdentifier
    )
    return MapConfigurationService(
      credentials: credentials,
      store: KeychainStore(service: credentials.bundleID + ".dev.map")
    )
  }
  #endif

  /// 고정된 인증 정보로 사용할 저장소와 클라이언트를 지정한다.
  ///
  /// - Parameters:
  ///   - credentials: 요청과 저장 항목의 범위를 결정하는 인증 정보다.
  ///   - store: 설정 한 건을 보관하는 저장소다.
  ///   - client: 지도 설정 조회 클라이언트다.
  ///   - now: 현재 시각을 반환하는 함수다.
  init(
    credentials: MapCredentials,
    store: any SecureDataStore,
    client: MapConfigurationClient = MapConfigurationClient(),
    now: @escaping @Sendable () -> Date = { Date() }
  ) {
    self.credentials = credentials
    self.scope = Data(SHA256.hash(data: Data(
      (credentials.bundleID + ":" + credentials.token).utf8
    )))
    self.store = store
    self.client = client
    self.now = now
  }

  /// 유효한 저장값을 사용하거나 서버에서 갱신한다.
  ///
  /// 한 호출자의 취소는 다른 호출자의 갱신을 중단하지 않는다.
  ///
  /// - Returns: 현재 인증 정보로 확인한 지도 키다.
  /// - Throws: 취소, 인증, 통신, 응답 또는 저장소 오류가 발생한다.
  func nativeAppKey() async throws -> String {
    try Task.checkCancellation()
    /// 완료 시 대기 상태를 해제해 다음 호출이 재시도할 수 있도록 한다.
    let task = self.pending ?? Task {
      defer { self.pending = nil }
      return try await self.resolve()
    }
    self.pending = task
    /// 대기 중 취소된 호출자에게는 키를 전달하지 않는다.
    let key = try await task.value
    try Task.checkCancellation()
    return key
  }

  /// 다른 인증 정보나 손상된 항목은 제거하고 최초 조회로 복구한다.
  ///
  /// - Returns: 현재 인증 범위에서 사용할 수 있는 항목이다.
  /// - Throws: Keychain을 읽거나 정리할 수 없으면 발생한다.
  private func load() async throws -> StoredMapConfiguration? {
    do {
      guard let data = try await self.store.data(forKey: self.account) else { return nil }
      guard let saved = try? JSONDecoder().decode(StoredMapConfiguration.self, from: data),
        saved.matches(self.scope) else {
        try await self.store.remove(forKey: self.account)
        return nil
      }
      return saved
    } catch {
      throw MapConfigurationError.storage
    }
  }

  /// 기기 시계가 뒤로 이동하거나 유효 기간이 끝나면 서버에 다시 확인한다.
  ///
  /// - Returns: 저장까지 완료한 지도 키다.
  /// - Throws: 인증 거절이나 조회 또는 저장 실패 시 이전 키를 반환하지 않는다.
  private func resolve() async throws -> String {
    /// 토큰과 앱 식별자가 일치하는 이전 설정이다.
    let saved = try await self.load()
    if let saved {
      /// 마지막 성공 응답 이후 지난 초 단위 시간이다.
      let elapsed = self.now().timeIntervalSince(saved.checkedAt)
      if elapsed >= 0 && elapsed < Double(saved.refreshAfterSeconds) {
        return saved.nativeAppKey
      }
    }

    /// 동일한 버전이라면 서버에서 키를 다시 보내지 않는다.
    let response: MapConfigurationResponse
    do {
      response = try await self.client.fetch(
        credentials: self.credentials,
        version: saved?.version
      )
    } catch MapConfigurationError.accessDenied(let status) {
      do {
        try await self.store.remove(forKey: self.account)
      } catch {
        throw MapConfigurationError.storage
      }
      throw MapConfigurationError.accessDenied(status)
    }

    guard let key = response.nativeAppKey ?? saved?.nativeAppKey else {
      throw MapConfigurationError.invalidResponse
    }
    /// 서버 간격이 길어도 하루에 한 번은 다음 사용 시 재확인한다.
    let record = StoredMapConfiguration(
      scope: self.scope,
      nativeAppKey: key,
      version: response.version,
      checkedAt: self.now(),
      refreshAfterSeconds: min(response.refreshAfterSeconds, 86_400)
    )
    do {
      try await self.store.save(JSONEncoder().encode(record), forKey: self.account)
    } catch {
      throw MapConfigurationError.storage
    }
    return key
  }
}
