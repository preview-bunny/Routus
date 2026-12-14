import Foundation

@MainActor
struct FavoritesViewModel {
  let store: FavoritesStore

  func load() throws -> [FavoritePlace] {
    try self.store.loadFavorites()
  }
}
