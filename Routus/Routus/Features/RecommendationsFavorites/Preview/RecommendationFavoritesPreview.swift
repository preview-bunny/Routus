import UIKit

final class RecommendationFavoritesPreview: UITabBarController {
  private lazy var browse = UIStoryboard(name: "RecommendationFavoritesPreview", bundle: nil)
    .instantiateViewController(identifier: "RecommendationPreviewMap")
    as RecommendationPreviewMapViewController
  private lazy var navigation = UINavigationController(rootViewController: self.browse)
  private var screens: RecommendationFavoritesScreens?
  private var resultSheet: UINavigationController?
  private var criteria = RecommendationCriteria()

  override func viewDidLoad() {
    super.viewDidLoad()
    let url = URL.applicationSupportDirectory
      .appendingPathComponent("RoutusPreview")
      .appendingPathComponent("Favorites.sqlite")
    do {
      let store = try CoreDataFavoritesStore(storeURL: url)
      let screens = RecommendationFavoritesScreens(store: store)
      self.screens = screens
      self.configureTabs(screens)
      self.prepareSampleFavorites(in: store)
    } catch {
      self.view.backgroundColor = .systemBackground
    }
  }

  override func viewDidAppear(_ animated: Bool) {
    super.viewDidAppear(animated)
    if self.screens == nil {
      self.showRoutusMessage("미리보기 저장소를 열지 못했어요")
    }
  }

  private func configureTabs(_ screens: RecommendationFavoritesScreens) {
    self.browse.onMapTap = { [weak self] in self?.toggleResultSheet() }
    self.browse.navigationItem.rightBarButtonItem = UIBarButtonItem(
      title: "AI 추천",
      style: .plain,
      target: self,
      action: #selector(self.openConditionsButtonDidTap)
    )
    self.navigation.tabBarItem = UITabBarItem(
      title: "지도",
      image: UIImage(systemName: "map"),
      selectedImage: UIImage(systemName: "map.fill")
    )

    let favorites = screens.favorites { [weak self] place, _ in
      self?.showSavedPlace(place)
    }
    let saved = UINavigationController(rootViewController: favorites)
    saved.tabBarItem = UITabBarItem(
      title: "즐겨찾기",
      image: UIImage(systemName: "heart"),
      selectedImage: UIImage(systemName: "heart.fill")
    )

    let profile = UIStoryboard(name: "RecommendationFavoritesPreview", bundle: nil)
      .instantiateViewController(withIdentifier: "RecommendationPreviewProfile")
    profile.view.backgroundColor = .recommendationCanvas
    let profileNavigation = UINavigationController(rootViewController: profile)
    profileNavigation.tabBarItem = UITabBarItem(
      title: "마이페이지",
      image: UIImage(systemName: "person.crop.circle"),
      selectedImage: UIImage(systemName: "person.crop.circle.fill")
    )

    self.viewControllers = [self.navigation, saved, profileNavigation]
    self.tabBar.tintColor = .recommendationTint
  }

  private func prepareSampleFavorites(in store: FavoritesStore) {
    let seededKey = "routus.preview.favoritesSeeded"
    guard !UserDefaults.standard.bool(forKey: seededKey) else { return }
    Task {
      do {
        if try store.loadFavorites().isEmpty {
          let sample = SamplePlaceSearchService()
          let request = PlaceSearchRequest.conditions(
            center: SamplePlaceSearchService.center, keyword: nil, filters: .init()
          )
          let places = try await sample.search(request).places
          let IDs = ["sample-cafe-1", "sample-walk-2", "sample-gallery-1"]
          for id in IDs {
            if let place = places.first(where: { $0.id == id }) {
              try store.save(place, recommendation: place.recommendation)
            }
          }
        }
        UserDefaults.standard.set(true, forKey: seededKey)
      } catch {
        // Favorites remains usable if the optional samples cannot be inserted.
      }
    }
  }

  @objc private func openConditionsButtonDidTap() {
    self.restoreConditions()
  }

  private func makeConditions() -> QuickSearchConditionsViewController? {
    self.screens?.conditions(criteria: self.criteria) { [weak self] criteria in
      self?.criteria = criteria
      self?.navigation.popToRootViewController(animated: false)
      self?.runSampleSearch(criteria)
    }
  }

  private func restoreConditions() {
    guard self.navigation.topViewController === self.browse,
          let controller = self.makeConditions() else { return }
    self.navigation.pushViewController(controller, animated: true)
  }

  private func runSampleSearch(_ criteria: RecommendationCriteria) {
    let loading = UIAlertController(
      title: "추천을 불러오는 중이에요",
      message: nil,
      preferredStyle: .alert
    )
    self.browse.present(loading, animated: false)
    let service = SamplePlaceSearchService(criteria: criteria, responseDelay: .milliseconds(350))
    let request = PlaceSearchRequest.conditions(
      center: SamplePlaceSearchService.center,
      keyword: nil,
      filters: criteria.filters
    )
    Task { [weak self] in
      do {
        let response = try await service.search(request)
        loading.dismiss(animated: false) { self?.showResults(response.places) }
      } catch {
        loading.dismiss(animated: false) {
          self?.showSearchMessage("추천 결과를 불러오지 못했어요")
        }
      }
    }
  }

  private func showResults(_ places: [Place]) {
    self.resultSheet = nil
    self.browse.show(places)
    guard !places.isEmpty else {
      self.showSearchMessage("조건에 맞는 장소가 없어요")
      return
    }
    let storyboard = UIStoryboard(name: "RecommendationResultsPreview", bundle: nil)
    let results = storyboard.instantiateViewController(identifier: "RecommendationResultsPreview")
      as RecommendationResultsPreviewViewController
    guard let screens = self.screens else { return }
    results.store = screens.store
    results.places = places
    results.onSelectPlace = { [weak self] place in self?.openRecommendation(place) }

    let sheet = UINavigationController(rootViewController: results)
    sheet.modalPresentationStyle = .pageSheet
    sheet.sheetPresentationController?.detents = [.medium(), .large()]
    sheet.sheetPresentationController?.prefersGrabberVisible = true
    sheet.sheetPresentationController?.largestUndimmedDetentIdentifier = .medium
    self.resultSheet = sheet
    self.browse.present(sheet, animated: true)
  }

  private func toggleResultSheet() {
    guard let sheet = self.resultSheet, self.navigation.topViewController === self.browse,
          self.selectedViewController === self.navigation else { return }
    if self.browse.presentedViewController === sheet {
      sheet.dismiss(animated: true)
    } else if self.browse.presentedViewController == nil {
      self.browse.present(sheet, animated: true)
    }
  }

  private func showSearchMessage(_ title: String) {
    let alert = UIAlertController(title: title, message: nil, preferredStyle: .alert)
    alert.addAction(UIAlertAction(title: "조건 다시 보기", style: .default) { [weak self] _ in
      self?.restoreConditions()
    })
    self.browse.present(alert, animated: true)
  }

  private func openRecommendation(_ place: Place) {
    guard let screens = self.screens, let sheet = self.resultSheet else { return }
    let controller = screens.recommendation(
      place: place,
      previewRouteOrigin: SamplePlaceSearchService.center
    ) { [weak self] destination in
      self?.resultSheet?.presentedViewController?.showRoutusMessage(
        "길찾기",
        message: "\(destination.name)의 도보 안내는 지도 통합 시 제공돼요."
      )
    }
    controller.modalPresentationStyle = .fullScreen
    sheet.present(controller, animated: true)
  }

  private func showSavedPlace(_ place: Place) {
    guard let selected = self.selectedViewController as? UINavigationController else { return }
    selected.topViewController?.showRoutusMessage(
      place.name,
      message: "선택한 장소는 ④의 장소 상세 화면으로 전달돼요."
    )
  }
}
