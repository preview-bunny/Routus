import UIKit

/// 하단 탭 구성과 탭별 Coordinator 연결을 맡는 최상위 Coordinator.
final class AppCoordinator {
  /// 하단 탭의 종류와 순서를 나타낸다.
  private enum Tab: Int {
    /// 메인 지도가 있는 홈 탭.
    case home
    /// 저장한 장소를 보여주는 즐겨찾기 탭.
    case favorites
    /// 마이페이지 탭.
    case my
  }

  /// Main.storyboard가 만든 하단 탭 바 컨트롤러.
  private let tabBarController: UITabBarController
  /// 앱 전체에서 공유하는 서비스 묶음.
  private let dependencies: AppDependencies
  /// 홈 탭의 화면 전환을 맡는 Coordinator.
  private var mainMapCoordinator: MainMapCoordinator?

  /// 탭 바 컨트롤러와 서비스 묶음으로 Coordinator를 만든다.
  ///
  /// - Parameters:
  ///   - tabBarController: 하단 탭 바 컨트롤러.
  ///   - dependencies: 앱 전체에서 공유하는 서비스 묶음.
  init(tabBarController: UITabBarController, dependencies: AppDependencies) {
    self.tabBarController = tabBarController
    self.dependencies = dependencies
  }

  /// 지도와 즐겨찾기 탭에 같은 저장소와 화면 전환을 연결한다.
  func start() {
    guard let homeNavigation = self.navigationController(for: .home),
          let mapViewController = homeNavigation.viewControllers.first as? MainMapViewController
    else {
      return
    }

    /// 홈 탭에 연결할 메인 지도 Coordinator.
    let coordinator = MainMapCoordinator(
      navigationController: homeNavigation,
      dependencies: self.dependencies
    )
    coordinator.onShowHome = { [weak self] in
      self?.tabBarController.selectedIndex = Tab.home.rawValue
    }
    coordinator.start(with: mapViewController)
    self.mainMapCoordinator = coordinator
    self.installFavoritesTab(using: coordinator)
    self.configureTabBarItems()
  }

  // MARK: Private

  /// 가운데 탭에 즐겨찾기를 연결하고 목록에서 선택한 장소의 상세를 엽니다.
  ///
  /// - Parameter coordinator: 공통 장소 상세에 데이터와 길찾기 동작을 전달합니다.
  private func installFavoritesTab(using coordinator: MainMapCoordinator) {
    /// 즐겨찾기 탭의 내비게이션과 목록을 구성한 스토리보드입니다.
    let storyboard = UIStoryboard(name: "Favorites", bundle: nil)
    /// 즐겨찾기 목록에서 열었던 상세를 같은 탭에 쌓는 내비게이션입니다.
    guard let navigation = storyboard.instantiateInitialViewController()
      as? UINavigationController,
          let favorites = navigation.topViewController as? FavoritesViewController else { return }
    if case let .success(store) = self.dependencies.favoritesStore {
      favorites.viewModel = FavoritesViewModel(store: store)
    }
    favorites.coordinator = coordinator
    self.tabBarController.viewControllers?[Tab.favorites.rawValue] = navigation
  }

  /// 탭에 해당하는 내비게이션 컨트롤러를 찾는다.
  ///
  /// - Parameter tab: 찾을 탭.
  /// - Returns: 탭에 해당하는 내비게이션 컨트롤러. 없으면 nil이다.
  private func navigationController(for tab: Tab) -> UINavigationController? {
    guard let controllers = self.tabBarController.viewControllers,
          controllers.indices.contains(tab.rawValue)
    else {
      return nil
    }
    return controllers[tab.rawValue] as? UINavigationController
  }

  /// 탭마다 제목과 아이콘을 설정한다.
  private func configureTabBarItems() {
    /// 탭, 제목, 기본·선택 아이콘 이름 묶음 목록.
    let items: [(Tab, String, String, String)] = [
      (.home, "지도", "map", "map.fill"),
      (.favorites, "즐겨찾기", "heart", "heart.fill"),
      (.my, "마이페이지", "person", "person.fill")
    ]
    for (tab, title, symbol, selectedSymbol) in items {
      self.navigationController(for: tab)?.tabBarItem = UITabBarItem(
        title: title,
        image: UIImage(systemName: symbol),
        selectedImage: UIImage(systemName: selectedSymbol)
      )
    }
  }
}
