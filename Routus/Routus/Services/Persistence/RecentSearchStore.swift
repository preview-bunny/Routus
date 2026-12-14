import Foundation

/// 최근 검색어를 `UserDefaults`에 보관한다. 간단한 설정성 데이터라 별도 저장소를 쓰지 않는다.
final class RecentSearchStore {
  /// 최근 검색어를 보관하는 최대 개수.
  static let maximumCount = 10
  /// 최근 검색어를 저장하는 UserDefaults 키.
  private static let storageKey = "routus.recentSearchKeywords"

  /// 값을 저장하는 UserDefaults.
  private let defaults: UserDefaults

  /// 값을 저장할 UserDefaults로 저장소를 만든다.
  ///
  /// - Parameter defaults: 값을 저장할 UserDefaults.
  init(defaults: UserDefaults = .standard) {
    self.defaults = defaults
  }

  /// 최신 검색어가 앞에 오는 목록.
  func keywords() -> [String] {
    return self.defaults.stringArray(forKey: Self.storageKey) ?? []
  }

  /// 같은 검색어는 한 번만 남기고 가장 앞으로 옮긴다.
  @discardableResult
  func add(_ keyword: String) -> [String] {
    /// 앞뒤 공백을 제거한 검색어.
    let trimmed = keyword.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmed.isEmpty else {
      return self.keywords()
    }
    /// 새 검색어를 반영한 목록.
    var updated = self.keywords().filter { $0 != trimmed }
    updated.insert(trimmed, at: 0)
    updated = Array(updated.prefix(Self.maximumCount))
    self.defaults.set(updated, forKey: Self.storageKey)
    return updated
  }

  /// 최근 검색어를 모두 지운다.
  func removeAll() {
    self.defaults.removeObject(forKey: Self.storageKey)
  }
}
