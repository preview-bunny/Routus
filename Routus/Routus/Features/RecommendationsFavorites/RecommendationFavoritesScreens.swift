import UIKit

@MainActor
struct RecommendationFavoritesScreens {
  let store: FavoritesEditingStore

  func conditions(
    criteria: RecommendationCriteria,
    onSubmit: @escaping (RecommendationCriteria) -> Void
  ) -> QuickSearchConditionsViewController {
    let storyboard = UIStoryboard(name: "QuickSearchConditions", bundle: nil)
    let controller = storyboard.instantiateViewController(identifier: "QuickSearchConditions")
      as QuickSearchConditionsViewController
    controller.viewModel = QuickSearchConditionsViewModel(criteria: criteria)
    controller.onSubmit = onSubmit
    controller.hidesBottomBarWhenPushed = true
    return controller
  }

  func recommendation(
    place: Place,
    previewRouteOrigin: Coordinate? = nil,
    onStartWalkingRoute: @escaping (Place) -> Void
  ) -> RecommendationDetailViewController {
    let storyboard = UIStoryboard(name: "RecommendationDetail", bundle: nil)
    let controller = storyboard.instantiateViewController(identifier: "RecommendationDetail")
      as RecommendationDetailViewController
    controller.viewModel = RecommendationDetailViewModel(place: place, store: self.store)
    controller.previewRouteOrigin = previewRouteOrigin
    controller.onStartWalkingRoute = onStartWalkingRoute
    controller.hidesBottomBarWhenPushed = true
    return controller
  }

  func favorites(onSelect: @escaping (Place, PlaceSearchMode) -> Void) -> FavoritesViewController {
    let storyboard = UIStoryboard(name: "Favorites", bundle: nil)
    let controller = storyboard.instantiateViewController(identifier: "Favorites")
      as FavoritesViewController
    controller.viewModel = FavoritesViewModel(store: self.store)
    controller.onSelectPlace = onSelect
    return controller
  }
}
