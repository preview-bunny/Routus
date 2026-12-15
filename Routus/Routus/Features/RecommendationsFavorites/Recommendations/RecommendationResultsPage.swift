/// 검색에서 받은 추천 후보를 열 곳씩 나누어 보여준다.
nonisolated struct RecommendationResultsPage: Equatable, Sendable {
  /// 페이지당 표시할 최대 장소 수다.
  private static let size = 10

  /// 현재 페이지가 시작하는 후보의 위치다.
  private var start = 0

  /// 한 페이지보다 많은 결과가 있어 다른 묶음을 표시할 수 있는지 알려준다.
  ///
  /// - Parameter count: 추천 후보의 전체 개수다.
  /// - Returns: 다음 묶음으로 전환할 수 있으면 참이다.
  func canAdvance(count: Int) -> Bool {
    count > Self.size
  }

  /// 다음 묶음으로 넘어가고 마지막 묶음 뒤에는 처음으로 돌아간다.
  ///
  /// - Parameter count: 추천 후보의 전체 개수다.
  mutating func advance(count: Int) {
    guard self.canAdvance(count: count) else { return }
    /// 다음 묶음의 시작 위치다.
    let next = self.start + Self.size
    self.start = next < count ? next : 0
  }

  /// 현재 묶음에 해당하는 장소를 원래 순서대로 반환한다.
  ///
  /// - Parameter places: 검색에서 받은 전체 추천 후보다.
  /// - Returns: 현재 페이지의 후보 목록이다.
  func places(in places: [Place]) -> [Place] {
    Array(places.dropFirst(self.start).prefix(Self.size))
  }
}
