import Foundation
import SwiftUI

/// 임시 시뮬레이터에서만 실행하는 키체인 확인용 앱이다.
@main
struct SimulatorApp: App {
  /// 검사 앱의 첫 화면이 열리면 한 단계의 결과를 기록한다.
  var body: some Scene {
    WindowGroup {
      Text("저장소 검사").task {
        /// 저장값은 기록하지 않고 단계별 성공 여부만 외부에 전달한다.
        let report = URL.documentsDirectory.appendingPathComponent("result.txt")

        do {
          try await self.run()

          try "PASS".write(to: report, atomically: true, encoding: .utf8)
        } catch {
          // 실패 보고서를 쓰지 못하면 실행 측에서 시간 초과로 감지한다.
          try? "FAIL \(error)".write(to: report, atomically: true, encoding: .utf8)
        }
      }
    }
  }

  /// 첫 실행에서 저장하고 다음 프로세스에서 유지 여부와 삭제 범위를 확인한다.
  ///
  /// - Throws: 시스템 저장 또는 검증 단계가 실패하면 발생한다.
  private func run() async throws {
    /// 다른 서비스의 같은 이름과 구별할 기본 저장소다.
    let store: any SecureDataStore = KeychainStore(service: "test.primary")
    /// 첫 항목을 삭제한 뒤에도 남아 있어야 하는 별도 저장소다.
    let other = KeychainStore(service: "test.secondary")
    /// 문자열 변환 없이 그대로 보존할 가상 바이트다.
    let sample = Data([0, 255, 1])
    if ProcessInfo.processInfo.arguments.contains("write") {
      guard
        try await store.data(forKey: "first") == nil
      else {
        throw Issue.initial
      }

      try await store.save(Data([2]), forKey: "first")

      try await store.save(sample, forKey: "first")

      try await store.save(Data(), forKey: "second")

      try await other.save(Data([3]), forKey: "first")

      return
    }

    guard
      try await store.data(forKey: "first") == sample
    else {
      throw Issue.reload
    }

    try await store.remove(forKey: "first")

    try await store.remove(forKey: "first")

    guard
      try await store.data(forKey: "first") == nil,
      try await store.data(forKey: "second") == Data(),
      try await other.data(forKey: "first") == Data([3])
    else {
      throw Issue.isolation
    }

    try await store.remove(forKey: "second")

    try await other.remove(forKey: "first")
  }

  /// 원본 데이터를 출력하지 않고 실패 단계를 표시한다.
  private enum Issue: Error {
    /// 새 기기에서 기존 항목이 발견됐다.
    case initial
    /// 재실행 후 갱신된 값이 일치하지 않는다.
    case reload
    /// 삭제 범위 또는 빈 데이터 처리가 잘못됐다.
    case isolation
  }
}
