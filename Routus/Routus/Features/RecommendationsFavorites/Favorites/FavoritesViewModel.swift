import Foundation

/// 즐겨찾기 필터와 편집 선택 상태를 관리한다.
@MainActor
struct FavoritesViewModel {
  /// 저장 장소와 관계없이 제공할 기본 카테고리다.
  private static let defaultCategories = ["카페", "산책", "전시"]

  /// 즐겨찾기를 읽고 저장하는 저장소다.
  let store: FavoritesStore
  /// 저장소에서 읽은 전체 즐겨찾기다.
  private(set) var favorites: [FavoritePlace] = []
  /// 현재 필터이며 값이 없으면 전체 장소를 표시한다.
  private(set) var category: String?
  /// 다중 선택 편집 모드인지 나타낸다.
  private(set) var isEditing = false
  /// 삭제 대상으로 선택한 장소 식별자다.
  private(set) var selectedIDs: Set<String> = []

  /// 전체와 기본 분류 및 추가 분류를 표시 순서대로 제공한다.
  var categories: [String?] {
    /// 기본 분류 외에 저장한 장소에서 발견한 분류다.
    let extra = Set(self.favorites.map { Self.filterName(for: $0.place.category) })
      .subtracting(Self.defaultCategories)
    return [nil] + (Self.defaultCategories + extra.sorted()).map(Optional.some)
  }

  /// 현재 카테고리에 해당하는 즐겨찾기다.
  var visibleFavorites: [FavoritePlace] {
    guard let category = self.category else { return self.favorites }
    return self.favorites.filter { Self.filterName(for: $0.place.category) == category }
  }

  /// 카페·산책·전시의 세부 이름을 같은 필터에 묶고 저장한 원본 이름은 유지한다.
  ///
  /// - Parameter category: 저장 장소가 가진 원래 카테고리다.
  /// - Returns: 해당 장소를 표시할 필터 이름이다.
  private static func filterName(for category: String) -> String {
    PlaceCategoryGroup(category: category)?.favoritesFilterName
      ?? category.trimmingCharacters(in: .whitespacesAndNewlines)
  }

  /// 현재 목록에서 편집을 시작할 수 있는지 나타낸다.
  var canEdit: Bool {
    self.store is FavoritesEditingStore && !self.visibleFavorites.isEmpty
  }

  /// 저장소에서 목록을 복원하고 더 이상 유효하지 않은 선택을 정리한다.
  ///
  /// - Throws: 저장소에서 즐겨찾기를 읽지 못하면 발생한다.
  mutating func reload() throws {
    self.favorites = try self.store.loadFavorites()
    if !self.categories.contains(self.category) {
      self.selectCategory(nil)
    }
    self.selectedIDs.formIntersection(self.visibleFavorites.map(\.place.id))
    if self.visibleFavorites.isEmpty {
      self.isEditing = false
    }
  }

  /// 카테고리를 바꾸고 기존 편집 선택을 해제한다.
  ///
  /// 새 카테고리가 비어 있으면 편집 모드를 종료한다.
  ///
  /// - Parameter category: 적용할 카테고리. 값이 없으면 전체를 표시한다.
  mutating func selectCategory(_ category: String?) {
    self.category = category
    self.selectedIDs.removeAll()
    if self.visibleFavorites.isEmpty {
      self.isEditing = false
    }
  }

  /// 목록의 편집 모드를 전환하고 선택을 초기화한다.
  mutating func toggleEditing() {
    guard self.isEditing || self.canEdit else { return }
    self.isEditing.toggle()
    self.selectedIDs.removeAll()
  }

  /// 편집 중인 장소를 삭제 대상에 추가하거나 제외한다.
  ///
  /// - Parameter placeID: 선택을 변경할 장소의 고유 식별자.
  mutating func toggleSelection(_ placeID: String) {
    guard self.isEditing else { return }
    if self.selectedIDs.remove(placeID) == nil {
      self.selectedIDs.insert(placeID)
    }
  }

  /// 지정한 장소를 삭제하고 카테고리와 선택 상태를 갱신한다.
  ///
  /// - Parameter placeIDs: 삭제할 장소의 고유 식별자 집합.
  /// - Returns: 삭제를 수행했으면 참.
  /// - Throws: 삭제할 레코드를 조회하거나 삭제 결과를 저장하지 못하면 발생한다.
  @discardableResult
  mutating func delete(_ placeIDs: Set<String>) throws -> Bool {
    guard let store = self.store as? FavoritesEditingStore, !placeIDs.isEmpty else {
      return false
    }

    try store.delete(placeIDs: placeIDs)
    self.favorites.removeAll { placeIDs.contains($0.place.id) }
    self.selectedIDs.subtract(placeIDs)
    if !self.categories.contains(self.category) {
      self.category = nil
    }
    if self.visibleFavorites.isEmpty {
      self.isEditing = false
    }
    return true
  }
}
