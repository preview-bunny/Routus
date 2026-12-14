@MainActor
protocol FavoritesEditingStore: FavoritesStore {
  func delete(placeIDs: Set<String>) throws
}
