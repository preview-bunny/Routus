import UIKit

final class RecommendationFavoritesPreview: UITabBarController {
  private let browse = UIViewController()
  private lazy var navigation = UINavigationController(rootViewController: self.browse)
  private var screens: RecommendationFavoritesScreens?
  private var criteria = RecommendationCriteria()

  override func viewDidLoad() {
    super.viewDidLoad()
    // Preview data stays separate from the store used by the integrated app.
    let url = URL.applicationSupportDirectory
      .appendingPathComponent("RoutusPreview")
      .appendingPathComponent("Favorites.sqlite")
    do {
      let store = try CoreDataFavoritesStore(storeURL: url)
      let screens = RecommendationFavoritesScreens(store: store)
      self.screens = screens
      self.configureTabs(screens)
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
    self.browse.view.backgroundColor = UIColor(named: "RoutusCanvas")
    self.browse.navigationItem.title = "샘플 추천"
    self.browse.navigationItem.rightBarButtonItem = UIBarButtonItem(
      title: "AI 추천",
      style: .plain,
      target: self,
      action: #selector(self.openConditionsButtonDidTap)
    )
    self.navigation.tabBarItem = UITabBarItem(
      title: "추천",
      image: UIImage(systemName: "sparkles"),
      tag: 0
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
    self.viewControllers = [self.navigation, saved]
    self.tabBar.tintColor = .routusGreen
    self.openConditions(animated: false)
  }

  @objc private func openConditionsButtonDidTap() {
    self.openConditions(animated: true)
  }

  private func openConditions(animated: Bool) {
    guard let screens = self.screens else { return }
    let controller = screens.conditions(criteria: self.criteria) { [weak self] criteria in
      self?.criteria = criteria
      self?.navigation.popToRootViewController(animated: false)
      self?.runSampleSearch(criteria)
    }
    self.navigation.pushViewController(controller, animated: animated)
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
          self?.browse.showRoutusMessage("추천 결과를 불러오지 못했어요")
        }
      }
    }
  }

  private func showResults(_ places: [Place]) {
    guard !places.isEmpty else {
      self.browse.showRoutusMessage("조건에 맞는 장소가 없어요", message: "선택한 조건을 바꿔보세요.")
      return
    }
    let storyboard = UIStoryboard(name: "RecommendationResultsPreview", bundle: nil)
    let results = storyboard.instantiateViewController(identifier: "RecommendationResultsPreview")
      as RecommendationResultsPreviewViewController
    results.places = places
    results.onSelectPlace = { [weak self] place in self?.openRecommendation(place) }

    let sheet = UINavigationController(rootViewController: results)
    sheet.modalPresentationStyle = .pageSheet
    sheet.sheetPresentationController?.detents = [.medium(), .large()]
    sheet.sheetPresentationController?.prefersGrabberVisible = true
    self.browse.present(sheet, animated: true)
  }

  private func openRecommendation(_ place: Place) {
    guard let screens = self.screens else { return }
    let controller = screens.recommendation(place: place) { [weak self] destination in
      self?.navigation.topViewController?.showRoutusMessage(
        "길찾기",
        message: "\(destination.name)의 도보 경로는 지도 통합 시 제공돼요."
      )
    }
    self.navigation.pushViewController(controller, animated: true)
  }

  private func showSavedPlace(_ place: Place) {
    guard let selected = self.selectedViewController as? UINavigationController else {
      return
    }
    selected.topViewController?.showRoutusMessage(
      place.name,
      message: "선택한 장소는 ④의 장소 상세 화면으로 전달돼요."
    )
  }
}
