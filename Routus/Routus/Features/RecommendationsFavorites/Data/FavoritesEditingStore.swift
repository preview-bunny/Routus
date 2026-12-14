@MainActor
protocol FavoritesEditingStore: FavoritesStore {
  func delete(placeIDs: Set<String>) throws
}

extension FavoritesEditingStore {
  @discardableResult
  func toggleFavorite(_ place: Place) throws -> Bool {
    if try self.loadFavorites().contains(where: { $0.place.id == place.id }) {
      try self.delete(placeIDs: [place.id])
      return false
    }
    try self.save(place, recommendation: place.recommendation)
    return true
  }
}
