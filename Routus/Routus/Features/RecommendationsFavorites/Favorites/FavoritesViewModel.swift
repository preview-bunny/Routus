import Foundation

@MainActor
struct FavoritesViewModel {
  private static let defaultCategories = ["카페", "산책", "전시"]

  let store: FavoritesStore
  private(set) var favorites: [FavoritePlace] = []
  private(set) var category: String?
  private(set) var isEditing = false
  private(set) var selectedIDs: Set<String> = []

  var categories: [String?] {
    let extra = Set(self.favorites.map(\.place.category)).subtracting(Self.defaultCategories)
    return [nil] + (Self.defaultCategories + extra.sorted()).map(Optional.some)
  }

  var visibleFavorites: [FavoritePlace] {
    guard let category = self.category else { return self.favorites }
    return self.favorites.filter { $0.place.category == category }
  }

  var canEdit: Bool {
    self.store is FavoritesEditingStore && !self.visibleFavorites.isEmpty
  }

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

  mutating func selectCategory(_ category: String?) {
    self.category = category
    self.selectedIDs.removeAll()
    if self.visibleFavorites.isEmpty {
      self.isEditing = false
    }
  }

  mutating func toggleEditing() {
    guard self.isEditing || self.canEdit else { return }
    self.isEditing.toggle()
    self.selectedIDs.removeAll()
  }

  mutating func toggleSelection(_ placeID: String) {
    guard self.isEditing else { return }
    if self.selectedIDs.remove(placeID) == nil {
      self.selectedIDs.insert(placeID)
    }
  }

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
