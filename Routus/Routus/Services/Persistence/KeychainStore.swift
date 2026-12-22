import Foundation
import Security

/// 기능별로 분리된 작은 비밀값을 저장한다.
nonisolated protocol SecureDataStore: Sendable {
  /// 지정한 항목의 값을 읽는다.
  ///
  /// - Parameter key: 저장소 안에서 항목을 구분하는 이름이다.
  /// - Returns: 저장된 원본 데이터이며 항목이 없으면 nil이다.
  /// - Throws: 이름이 잘못됐거나 저장소를 읽을 수 없으면 발생한다.
  func data(forKey key: String) async throws -> Data?

  /// 같은 이름의 값이 있으면 새 값으로 갱신한다.
  ///
  /// - Parameters:
  ///   - data: 저장할 원본 데이터다.
  ///   - key: 저장소 안에서 항목을 구분하는 이름이다.
  /// - Throws: 이름이 잘못됐거나 저장할 수 없으면 발생한다.
  func save(_ data: Data, forKey key: String) async throws

  /// 지정한 항목만 삭제하며 이미 없는 항목은 무시한다.
  ///
  /// - Parameter key: 삭제할 항목의 이름이다.
  /// - Throws: 이름이 잘못됐거나 삭제할 수 없으면 발생한다.
  func remove(forKey key: String) async throws
}

/// 원본 데이터와 항목 이름을 포함하지 않는 저장소 오류다.
nonisolated enum KeychainError: Error, Equatable {
  /// 서비스 또는 항목 이름이 비어 있다.
  case invalidIdentifier
  /// 시스템이 성공을 반환했지만 데이터가 없다.
  case invalidResponse
  /// 잠금 등 시스템에서 보고한 오류를 보존한다.
  case status(OSStatus)
}

/// 기기가 잠금 해제된 동안에만 읽을 수 있는 기기 전용 저장소다.
actor KeychainStore {
  /// 기능 간 이름 충돌을 막는 고정된 서비스 이름이다.
  private let service: String
  /// 동기식 시스템 호출을 테스트에서 대체할 수 있게 분리한다.
  private let client: KeychainClient

  /// 지정한 서비스에 속한 항목만 관리한다.
  ///
  /// - Parameters:
  ///   - service: 앱 안에서 기능을 구분하는 영구적인 이름이다.
  ///   - client: 실제 키체인 또는 테스트용 연산 모음이다.
  init(service: String, client: KeychainClient = .system) {
    self.service = service
    self.client = client
  }

  /// 읽기와 변경에 공통으로 사용할 정확한 대상만 지정한다.
  ///
  /// - Parameter key: 서비스 내 항목 이름이다.
  /// - Returns: 동기화하지 않는 일반 비밀번호 항목의 식별 조건이다.
  /// - Throws: 빈 이름 또는 공백뿐인 이름이면 발생한다.
  private func query(for key: String) throws -> [String: Any] {
    guard
      !self.service.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
      !key.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    else {
      throw KeychainError.invalidIdentifier
    }

    return [
      kSecClass as String: kSecClassGenericPassword,
      kSecAttrService as String: self.service,
      kSecAttrAccount as String: key,
      kSecAttrSynchronizable as String: false
    ]
  }
}

/// 같은 인스턴스의 저장과 조회가 서로 끼어들지 않도록 직렬로 실행한다.
extension KeychainStore: SecureDataStore {
  /// 한 항목을 읽고 접근 실패와 미저장을 구분한다.
  ///
  /// - Parameter key: 조회할 항목 이름이다.
  /// - Returns: 저장한 데이터이며 없는 항목은 nil이다.
  /// - Throws: 식별자, 시스템 상태 또는 응답 형식이 잘못되면 발생한다.
  func data(forKey key: String) throws -> Data? {
    /// 데이터 한 건만 반환하도록 지정한 조회 조건이다.
    var query = try self.query(for: key)
    query[kSecReturnData as String] = true
    query[kSecMatchLimit as String] = kSecMatchLimitOne

    /// 조회 결과의 상태 코드와 원본 데이터다.
    let (status, data) = self.client.read(query)
    if status == errSecItemNotFound {
      return nil
    }
    guard
      status == errSecSuccess
    else {
      throw KeychainError.status(status)
    }
    guard
      let data
    else {
      throw KeychainError.invalidResponse
    }

    return data
  }

  /// 중복이면 기존 항목을 삭제하지 않고 값과 보호 설정을 갱신한다.
  ///
  /// - Parameters:
  ///   - data: 저장할 바이트다.
  ///   - key: 추가하거나 갱신할 항목 이름이다.
  /// - Throws: 식별자가 잘못됐거나 추가 또는 갱신이 실패하면 발생한다.
  func save(_ data: Data, forKey key: String) throws {
    /// 갱신 시에도 동일한 항목만 선택한다.
    let query = try self.query(for: key)

    /// 다른 기기로 이전하지 않는 데이터와 접근 조건이다.
    let values: [String: Any] = [
      kSecValueData as String: data,
      kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlockedThisDeviceOnly
    ]

    /// 최초 저장이 중복인 경우에만 갱신한다.
    var status = self.client.add(query.merging(values) { _, new in new })
    if status == errSecDuplicateItem {
      status = self.client.update(query, values)
    }
    guard
      status == errSecSuccess
    else {
      throw KeychainError.status(status)
    }
  }

  /// 하나의 항목을 지우며 반복 삭제를 허용한다.
  ///
  /// - Parameter key: 삭제할 항목 이름이다.
  /// - Throws: 잘못된 이름이거나 항목 없음 외의 시스템 오류가 발생하면 전달한다.
  func remove(forKey key: String) throws {
    /// 시스템의 삭제 결과다.
    let status = self.client.remove(try self.query(for: key))
    guard
      status == errSecSuccess || status == errSecItemNotFound
    else {
      throw KeychainError.status(status)
    }
  }
}

/// 키체인 시스템 함수만 교체할 수 있도록 모은 호출 경계다.
nonisolated struct KeychainClient: Sendable {
  /// 조회 조건에 해당하는 데이터와 상태를 가져온다.
  let read: @Sendable ([String: Any]) -> (OSStatus, Data?)
  /// 새 항목을 추가한다.
  let add: @Sendable ([String: Any]) -> OSStatus
  /// 검색 조건에 일치하는 항목의 속성을 갱신한다.
  let update: @Sendable ([String: Any], [String: Any]) -> OSStatus
  /// 검색 조건에 일치하는 항목을 삭제한다.
  let remove: @Sendable ([String: Any]) -> OSStatus

  /// 앱의 기본 접근 그룹을 사용하는 시스템 구현이다.
  static let system = KeychainClient(
    read: { query in
      /// 조회 성공 시 반환되는 객체다.
      var item: CFTypeRef?
      /// 데이터 변환 실패와 시스템 오류를 구분하기 위한 상태 코드다.
      let status = SecItemCopyMatching(query as CFDictionary, &item)
      return (status, item as? Data)
    },
    add: { SecItemAdd($0 as CFDictionary, nil) },
    update: { SecItemUpdate($0 as CFDictionary, $1 as CFDictionary) },
    remove: { SecItemDelete($0 as CFDictionary) }
  )
}
