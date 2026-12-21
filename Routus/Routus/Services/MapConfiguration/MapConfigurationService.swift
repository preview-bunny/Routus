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
  /// 두 빌드에서 같은 앱의 저장 항목을 찾는 식별자다.
  private let bundleID: String
  /// 최초 등록 또는 교체를 위해 명시적으로 전달한 인증 정보다.
  private let supplied: MapCredentials?
  /// 서버가 허용한 토큰만 설정 캐시와 분리해 저장한다.
  private let tokenAccount = "developer-token.v1"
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

  /// 팀 내부 Debug와 Release에서 같은 개발용 설정을 사용한다.
  ///
  /// - Returns: 개인 Scheme 또는 저장된 토큰을 사용할 서비스다.
  /// - Throws: 번들 식별자가 없거나 잘못된 토큰을 명시한 경우 발생한다.
  static func development() throws -> MapConfigurationService {
    guard
      let bundleID = Bundle.main.bundleIdentifier
    else {
      throw MapConfigurationError.invalidCredentials
    }

    return try MapConfigurationService(
      bundleID: bundleID,
      schemeToken: ProcessInfo.processInfo.environment["ROUTUS_MAP_DEV_TOKEN"],
      store: KeychainStore(service: bundleID + ".dev.map")
    )
  }

  /// 현재 실행 환경과 저장소를 연결한다.
  ///
  /// - Parameters:
  ///   - bundleID: 실행 중인 앱 식별자다.
  ///   - schemeToken: 명시한 토큰이며 환경 변수가 없을 때만 저장값을 찾는다.
  ///   - store: 토큰과 설정을 각각 저장할 공통 저장소다.
  ///   - client: 지도 설정 조회 클라이언트다.
  ///   - now: 현재 시각을 반환하는 함수다.
  /// - Throws: 식별자나 명시한 토큰의 형식이 잘못되면 발생한다.
  init(
    bundleID: String,
    schemeToken: String?,
    store: any SecureDataStore,
    client: MapConfigurationClient = MapConfigurationClient(),
    now: @escaping @Sendable () -> Date = { Date() }
  ) throws {
    guard
      MapCredentials.isValidBundleID(bundleID)
    else {
      throw MapConfigurationError.invalidCredentials
    }

    self.bundleID = bundleID
    self.supplied = try schemeToken.map { try MapCredentials(token: $0, bundleID: bundleID) }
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

  /// 저장된 토큰을 검사하고 손상된 인증 정보는 설정과 함께 비운다.
  ///
  /// - Returns: 사용 가능한 토큰이며 미등록 상태이면 nil이다.
  /// - Throws: 저장소 접근에 실패하면 발생한다.
  private func storedCredentials() async throws -> MapCredentials? {
    do {
      guard
        let data = try await self.store.data(forKey: self.tokenAccount)
      else {
        return nil
      }
      guard
        let credentials = try? MapCredentials(
          token: String(data: data, encoding: .utf8),
          bundleID: self.bundleID
        )
      else {
        try await self.clearCredentials()

        return nil
      }

      return credentials
    } catch {
      throw MapConfigurationError.storage
    }
  }

  /// 하나의 삭제가 실패해도 나머지 항목까지 삭제를 시도한다.
  ///
  /// - Throws: 한 항목이라도 삭제에 실패하면 발생한다.
  private func clearCredentials() async throws {
    /// 삭제할 두 항목 중 오류가 발생했는지 기록한다.
    var failed = false
    for key in [self.tokenAccount, self.account] {
      do {
        try await self.store.remove(forKey: key)
      } catch {
        failed = true
      }
    }
    if failed {
      throw MapConfigurationError.storage
    }
  }

  /// 다른 인증 정보나 손상된 항목은 제거하고 최초 조회로 복구한다.
  ///
  /// - Parameter scope: 현재 토큰과 앱 식별자를 함께 검증하는 값이다.
  ///
  /// - Returns: 현재 인증 범위에서 사용할 수 있는 항목이다.
  /// - Throws: Keychain을 읽거나 정리할 수 없으면 발생한다.
  private func load(scope: Data) async throws -> StoredMapConfiguration? {
    do {
      guard
        let data = try await self.store.data(forKey: self.account)
      else {
        return nil
      }
      guard
        let saved = try? JSONDecoder().decode(StoredMapConfiguration.self, from: data),
        saved.matches(scope)
      else {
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
    /// 환경 변수가 없는 직접 실행에서도 등록된 토큰을 사용할 수 있다.
    let stored = try await self.storedCredentials()

    guard
      let credentials = self.supplied ?? stored
    else {
      throw MapConfigurationError.invalidCredentials
    }

    /// 등록과 교체는 캐시가 남아 있어도 서버에서 먼저 인증한다.
    let registering = stored?.token != credentials.token

    /// 설정 항목에는 토큰 대신 앱과 토큰 조합의 검증값만 넣는다.
    let scope = Data(SHA256.hash(data: Data(
      (credentials.bundleID + ":" + credentials.token).utf8
    )))

    /// 등록한 토큰이 일치할 때만 이전 버전을 활용한다.
    let saved = registering ? nil : try await self.load(scope: scope)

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
        credentials: credentials,
        version: saved?.version
      )
    } catch MapConfigurationError.accessDenied(let status) {
      try await self.clearCredentials()

      throw MapConfigurationError.accessDenied(status)
    }

    guard
      let key = response.nativeAppKey ?? saved?.nativeAppKey
    else {
      throw MapConfigurationError.invalidResponse
    }

    /// 서버 간격이 길어도 하루에 한 번은 다음 사용 시 재확인한다.
    let record = StoredMapConfiguration(
      scope: scope,
      nativeAppKey: key,
      version: response.version,
      checkedAt: self.now(),
      refreshAfterSeconds: min(response.refreshAfterSeconds, 86_400)
    )

    do {
      try await self.store.save(JSONEncoder().encode(record), forKey: self.account)

      if registering {
        do {
          try await self.store.save(Data(credentials.token.utf8), forKey: self.tokenAccount)
        } catch {
          // 등록이 끝나지 않은 토큰의 설정은 재실행 시 사용할 수 없다.
          try await self.store.remove(forKey: self.account)

          throw MapConfigurationError.storage
        }
      }
    } catch {
      throw MapConfigurationError.storage
    }

    return key
  }
}
