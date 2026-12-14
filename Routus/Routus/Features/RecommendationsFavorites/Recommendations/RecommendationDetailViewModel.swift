import Foundation

@MainActor
struct RecommendationDetailViewModel {
  let place: Place
  let store: FavoritesStore

  var title: String { self.place.recommendation?.activityName ?? self.place.name }
  var reason: String? { self.place.recommendation?.reason ?? self.place.details?.summary }

  var duration: String? {
    guard let seconds = self.place.recommendation?.estimatedDurationSeconds else { return nil }
    return "예상 시간 · 약 \(Int((Double(seconds) / 60).rounded(.up)))분"
  }

  var cost: String? {
    guard let cost = self.place.recommendation?.estimatedCostKRWPerPerson else { return nil }
    return "예상 비용 · 1인 \(cost.formatted())원"
  }

  func isSaved() throws -> Bool {
    try self.store.loadFavorites().contains { $0.place.id == self.place.id }
  }

  func save() throws {
    try self.store.save(self.place, recommendation: self.place.recommendation)
  }
}
