import Foundation
import Security
import Synchronization

/// 실제 키체인 대신 한 항목을 보관하고 모든 시스템 호출의 범위를 검사한다.
nonisolated final class MemoryItem: Sendable {
  /// 테스트 중 저장한 바이트다.
  private let value = Mutex<Data?>(nil)

  /// 서비스와 항목 이름을 포함한 대상 조건이 정확한지 검사한다.
  ///
  /// - Parameter query: 시스템에 전달할 검색 조건이다.
  /// - Returns: 테스트용 로컬 항목만 지정했으면 참이다.
  private func matches(_ query: [String: Any]) -> Bool {
    return query[kSecClass as String] as? String == kSecClassGenericPassword as String
      && query[kSecAttrService as String] as? String == "test"
      && query[kSecAttrAccount as String] as? String == "item"
      && query[kSecAttrSynchronizable as String] as? Bool == false
  }

  /// 기기 전용 보호 속성을 지정한 경우에만 저장할 값을 반환한다.
  ///
  /// - Parameter attributes: 추가 또는 변경할 속성이다.
  /// - Returns: 보호 수준이 일치하면 저장 데이터, 아니면 nil이다.
  private func protectedValue(_ attributes: [String: Any]) -> Data? {
    guard
      attributes[kSecAttrAccessible as String] as? String
        == kSecAttrAccessibleWhenUnlockedThisDeviceOnly as String
    else {
      return nil
    }

    return attributes[kSecValueData as String] as? Data
  }

  /// 시스템의 중복 및 미저장 응답을 재현하는 연산 모음이다.
  var client: KeychainClient {
    return KeychainClient(
      read: { query in
        guard
          self.matches(query),
          query[kSecReturnData as String] as? Bool == true,
          query[kSecMatchLimit as String] as? String == kSecMatchLimitOne as String
        else {
          return (errSecParam, nil)
        }

        return self.value.withLock { ($0 == nil ? errSecItemNotFound : errSecSuccess, $0) }
      },
      add: { attributes in
        guard
          self.matches(attributes),
          let data = self.protectedValue(attributes)
        else {
          return errSecParam
        }

        return self.value.withLock { stored in
          guard
            stored == nil
          else {
            return errSecDuplicateItem
          }

          stored = data
          return errSecSuccess
        }
      },
      update: { query, attributes in
        guard
          self.matches(query),
          let data = self.protectedValue(attributes)
        else {
          return errSecParam
        }

        self.value.withLock { $0 = data }
        return errSecSuccess
      },
      remove: { query in
        guard
          self.matches(query)
        else {
          return errSecParam
        }

        return self.value.withLock { stored in
          guard
            stored != nil
          else {
            return errSecItemNotFound
          }

          stored = nil
          return errSecSuccess
        }
      }
    )
  }
}

/// 시스템 저장소에 접근하지 않는 자동 검사다.
@main
struct Checks {
  /// 예상한 저장소 오류만 통과시킨다.
  ///
  /// - Parameters:
  ///   - expected: 기대하는 오류다.
  ///   - action: 실패해야 하는 연산이다.
  /// - Throws: 예상하지 못한 종류의 오류를 전달한다.
  static func expect(_ expected: KeychainError, action: () async throws -> Void) async throws {
    do {
      try await action()

      fatalError("저장소 오류 누락")
    } catch let error as KeychainError {
      precondition(error == expected, "저장소 오류 불일치")
    }
  }

  /// 저장과 오류 처리 계약을 확인한다.
  ///
  /// - Throws: 예상하지 못한 저장소 오류를 전달한다.
  static func main() async throws {
    /// 실제 저장소 대신 시스템 함수만 교체한다.
    let store: any SecureDataStore = KeychainStore(service: "test", client: MemoryItem().client)

    /// 오류 없이 항목이 없는 상태다.
    let missing = try await store.data(forKey: "item")

    precondition(missing == nil)

    try await store.save(Data(), forKey: "item")

    /// 비어 있는 데이터는 미저장과 구별한다.
    let empty = try await store.data(forKey: "item")

    precondition(empty == Data())

    try await store.save(Data([0, 255]), forKey: "item")

    /// 갱신 후 읽은 바이트다.
    let updated = try await store.data(forKey: "item")

    precondition(updated == Data([0, 255]))

    try await store.remove(forKey: "item")

    try await store.remove(forKey: "item")

    /// 삭제 후에는 처음과 같은 상태다.
    let removed = try await store.data(forKey: "item")

    precondition(removed == nil)
    print("PASS 미저장·빈 값·중복 갱신·반복 삭제와 보호 속성")

    try await withThrowingTaskGroup(of: Void.self) { group in
      for byte in UInt8(1)...16 {
        group.addTask {
          try await store.save(Data(repeating: byte, count: 32), forKey: "item")
        }
      }

      try await group.waitForAll()
    }

    /// 동시 요청의 순서와 관계없이 마지막에 저장된 한 건이 온전히 남아야 한다.
    let finalValue = try await store.data(forKey: "item")

    guard
      let byte = finalValue?.first,
      (1...16).contains(byte)
    else {
      fatalError("동시 저장 결과 누락")
    }

    precondition(finalValue == Data(repeating: byte, count: 32))
    print("PASS 같은 항목에 대한 동시 저장 16건")

    /// 공백만 포함한 서비스 이름이다.
    let invalid = KeychainStore(service: " ", client: MemoryItem().client)

    try await self.expect(.invalidIdentifier) { try await invalid.remove(forKey: "item") }

    try await self.expect(.invalidIdentifier) { _ = try await store.data(forKey: "") }

    try await self.expect(.invalidIdentifier) { try await store.save(Data(), forKey: " \n") }

    try await self.expect(.invalidIdentifier) { try await store.remove(forKey: " ") }
    print("PASS 잘못된 서비스와 항목 이름 차단")

    /// 잠금 또는 권한 오류를 모의한다.
    let denied = KeychainStore(service: "test", client: KeychainClient(
      read: { _ in (errSecInteractionNotAllowed, nil) },
      add: { _ in errSecAuthFailed },
      update: { _, _ in fatalError("추가 실패 후 갱신 금지") },
      remove: { _ in errSecInteractionNotAllowed }
    ))

    try await self.expect(.status(errSecInteractionNotAllowed)) {
      _ = try await denied.data(forKey: "item")
    }
    try await self.expect(.status(errSecAuthFailed)) {
      try await denied.save(Data(), forKey: "item")
    }
    try await self.expect(.status(errSecInteractionNotAllowed)) {
      try await denied.remove(forKey: "item")
    }
    print("PASS 읽기·추가·삭제 오류 보존")

    /// 시스템의 잘못된 반환과 중복 갱신 실패를 모의한다.
    let broken = KeychainStore(service: "test", client: KeychainClient(
      read: { _ in (errSecSuccess, nil) },
      add: { _ in errSecDuplicateItem },
      update: { _, _ in errSecAuthFailed },
      remove: { _ in fatalError("갱신 중 기존 항목 삭제 금지") }
    ))

    try await self.expect(.invalidResponse) { _ = try await broken.data(forKey: "item") }
    try await self.expect(.status(errSecAuthFailed)) {
      try await broken.save(Data(), forKey: "item")
    }
    print("PASS 잘못된 응답과 갱신 실패 구분")
  }
}
