import Foundation

/// 최근 검색어를 `UserDefaults`에 보관한다. 간단한 설정성 데이터라 별도 저장소를 쓰지 않는다.
final class RecentSearchStore {
  /// 최근 검색어를 보관하는 최대 개수다.
  static let maximumCount = 5
  /// 최근 검색어를 저장하는 UserDefaults 키다.
  private static let storageKey = "routus.recentSearchKeywords"
  /// 기존 장소 검색 화면이 최근 검색어를 저장하던 키다.
  private static let legacyStorageKey = "placeSearch.recentKeywords"

  /// 값을 저장하는 UserDefaults다.
  private let defaults: UserDefaults

  /// 값을 저장할 UserDefaults로 저장소를 만든다.
  ///
  /// - Parameter defaults: 값을 저장할 UserDefaults.
  init(defaults: UserDefaults = .standard) {
    self.defaults = defaults
    self.migrateLegacyKeywords()
    _ = self.keywords()
  }

  /// 초과 기록을 저장소에서 제거하고 최신 검색어부터 반환한다.
  ///
  /// - Returns: 최대 5개의 최근 검색어다.
  func keywords() -> [String] {
    /// 최근 순서대로 기기에 저장된 검색어다.
    let stored = self.defaults.stringArray(forKey: Self.storageKey) ?? []
    guard
      stored.count > Self.maximumCount
    else {
      return stored
    }

    /// 보관 상한 안에 들어가는 최신 검색어다.
    let recent = Array(stored.prefix(Self.maximumCount))
    self.defaults.set(recent, forKey: Self.storageKey)

    return recent
  }

  /// 같은 검색어는 한 번만 남기고 가장 앞으로 옮긴다.
  ///
  /// - Parameter keyword: 새로 제출한 검색어다.
  /// - Returns: 추가 후 기기에 보관되는 최근 검색어 목록이다.
  @discardableResult
  func add(_ keyword: String) -> [String] {
    /// 앞뒤 공백을 제거한 검색어다.
    let trimmed = keyword.trimmingCharacters(in: .whitespacesAndNewlines)
    guard
      !trimmed.isEmpty
    else {
      return self.keywords()
    }

    /// 새 검색어를 반영한 목록이다.
    var updated = self.keywords().filter { $0.caseInsensitiveCompare(trimmed) != .orderedSame }
    updated.insert(trimmed, at: 0)
    updated = Array(updated.prefix(Self.maximumCount))
    self.defaults.set(updated, forKey: Self.storageKey)

    return updated
  }

  /// 선택한 검색어를 기기 저장소에서 지운다.
  ///
  /// - Parameter keyword: 최근 검색어 목록에서 삭제할 항목이다.
  /// - Returns: 해당 검색어를 삭제했으면 true다.
  func remove(_ keyword: String) -> Bool {
    /// 선택한 항목을 삭제한 뒤 다시 저장할 최근 검색어다.
    var updated = self.keywords()
    /// 기기 저장소에 기록된 삭제 대상 항목의 위치다.
    guard
      let index = updated.firstIndex(of: keyword)
    else {
      return false
    }

    updated.remove(at: index)
    self.defaults.set(updated, forKey: Self.storageKey)

    return true
  }

  /// 최근 검색어를 모두 지운다.
  func removeAll() {
    self.defaults.removeObject(forKey: Self.storageKey)
  }

  /// 기존 검색 화면의 기록을 이전하고 구형 저장 키를 삭제한다.
  private func migrateLegacyKeywords() {
    /// 이전 검색 화면이 별도 키에 저장한 검색어다.
    guard let legacy = self.defaults.stringArray(forKey: Self.legacyStorageKey) else { return }

    if self.defaults.object(forKey: Self.storageKey) == nil {
      self.defaults.set(Array(legacy.prefix(Self.maximumCount)), forKey: Self.storageKey)
    }
    self.defaults.removeObject(forKey: Self.legacyStorageKey)
  }
}
