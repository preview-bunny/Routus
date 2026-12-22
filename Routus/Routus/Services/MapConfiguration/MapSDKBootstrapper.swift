import Foundation

/// 여러 지도가 함께 기다리는 앱 단위 SDK 초기화 작업이다.
///
/// 초기화 함수 호출 이후의 인증과 지도 생성은 각 엔진이 담당한다.
@MainActor
final class MapSDKBootstrapper {
  /// 서버 또는 Keychain에서 검증된 키를 가져온다.
  private let load: () async throws -> String
  /// 준비한 키를 SDK에 전달하고 별도로 보관하지 않는다.
  private let initialize: (String) -> Void
  /// 초기화 중에만 공유하는 작업이다.
  private var pending: Task<Void, Error>?
  /// 이번 앱 실행에서 SDK 초기화 함수를 호출했는지 나타낸다.
  private var initialized = false

  /// 설정 조회와 SDK 초기화 동작을 연결한다.
  ///
  /// - Parameters:
  ///   - load: 유효한 지도 키를 반환하는 비동기 함수다.
  ///   - initialize: 메인 액터에서 실행할 SDK 초기화 함수다.
  init(load: @escaping () async throws -> String, initialize: @escaping (String) -> Void) {
    self.load = load
    self.initialize = initialize
  }

  /// 동시 요청은 하나로 합치고 실패 후 다음 요청에서 다시 시도한다.
  ///
  /// - Throws: 설정 조회에 실패하거나 대기하던 화면이 취소되면 발생한다.
  func prepare() async throws {
    try Task.checkCancellation()

    guard !self.initialized else { return }

    /// 개별 화면이 취소돼도 다른 화면의 초기화는 계속 진행한다.
    let task = self.pending ?? Task {
      defer { self.pending = nil }

      /// 검증된 키만 초기화 함수에 넘긴다.
      let key = try await self.load()

      guard
        MapConfigurationResponse.isValidKey(key)
      else {
        throw MapConfigurationError.invalidResponse
      }

      self.initialize(key)
      self.initialized = true
    }

    self.pending = task

    try await task.value

    try Task.checkCancellation()
  }
}

/// 외부 오류 본문이나 인증 정보를 노출하지 않는 지도 안내다.
extension MapConfigurationError {
  /// 현재 오류에서 복구하기 위해 필요한 동작을 안내한다.
  var mapMessage: String {
    switch self {
    case .invalidCredentials, .accessDenied:
      return "지도 접근 권한을 확인해 주세요. 개인 스킴에 유효한 토큰을 설정하고 다시 실행해 주세요."
    case .storage:
      return "지도 설정을 읽지 못했어요. 기기 잠금을 해제한 뒤 다시 시도해 주세요."
    case .network:
      return "지도 설정을 불러오지 못했어요. 네트워크 연결을 확인해 주세요."
    case .http(429):
      return "지도 요청이 많아요. 잠시 후 다시 시도해 주세요."
    case .http, .invalidResponse:
      return "지도 설정을 확인할 수 없어요. 잠시 후 다시 시도해 주세요."
    }
  }
}
