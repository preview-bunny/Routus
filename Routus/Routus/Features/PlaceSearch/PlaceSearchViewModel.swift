import Foundation

/// 장소 검색어를 정리하고 최근 검색 기록을 관리한다.
struct PlaceSearchViewModel {
  /// 기기의 설정 저장소에서 최근 검색어 배열을 찾는 키다.
  private static let historyKey = "placeSearch.recentKeywords"
  /// 기기에 보관하는 최근 검색어의 최대 개수다.
  private static let historyLimit = 5

  /// 최근 검색어를 읽고 쓰는 기기 설정 저장소다.
  private let defaults: UserDefaults
  /// 최근에 제출한 순서대로 정렬된 검색어 목록이다.
  private(set) var recentKeywords: [String]

  /// 저장소에서 최신 검색어를 불러오고 보관 상한을 넘는 기록을 제거한다.
  ///
  /// - Parameter defaults: 검색 기록을 읽고 쓸 기기 설정 저장소다.
  init(defaults: UserDefaults = .standard) {
    /// 이전 버전이 저장한 검색어를 포함한 기존 기록이다.
    let storedKeywords = defaults.stringArray(forKey: Self.historyKey) ?? []

    self.defaults = defaults
    self.recentKeywords = Array(storedKeywords.prefix(Self.historyLimit))

    if storedKeywords.count > Self.historyLimit {
      self.defaults.set(self.recentKeywords, forKey: Self.historyKey)
    }
  }

  /// 검색어 양쪽의 공백을 제거하고 유효한 검색어를 기록의 맨 앞에 저장한다.
  ///
  /// 영문 대소문자만 다른 기존 검색어는 새 항목으로 갱신한다.
  ///
  /// - Parameter input: 검색 화면에서 입력하거나 선택한 원본 검색어다.
  /// - Returns: 앞뒤 공백을 제거한 검색어다. 빈 문자열이면 `nil`을 반환한다.
  mutating func submit(_ input: String) -> String? {
    /// 앞뒤 공백과 줄바꿈을 제거한 검색어다.
    let keyword = input.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !keyword.isEmpty else { return nil }

    self.recentKeywords.removeAll { $0.caseInsensitiveCompare(keyword) == .orderedSame }
    self.recentKeywords.insert(keyword, at: 0)
    self.recentKeywords = Array(self.recentKeywords.prefix(Self.historyLimit))
    self.defaults.set(self.recentKeywords, forKey: Self.historyKey)

    return keyword
  }

  /// 현재 목록과 기기 저장소의 최근 검색어를 모두 지운다.
  mutating func clearHistory() {
    self.recentKeywords.removeAll()
    self.defaults.removeObject(forKey: Self.historyKey)
  }

  /// 선택한 검색어를 제거하고 남은 목록을 기기에 저장한다.
  ///
  /// - Parameter keyword: 최근 검색 목록에서 삭제할 검색어다.
  /// - Returns: 항목을 삭제했으면 `true`, 항목을 찾을 수 없으면 `false`를 반환한다.
  mutating func removeKeyword(_ keyword: String) -> Bool {
    /// 삭제할 검색어의 현재 목록 위치다.
    guard let index = self.recentKeywords.firstIndex(of: keyword) else { return false }

    self.recentKeywords.remove(at: index)
    self.defaults.set(self.recentKeywords, forKey: Self.historyKey)

    return true
  }
}
