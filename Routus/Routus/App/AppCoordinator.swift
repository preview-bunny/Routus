import UIKit

/// 하단 탭 구성과 탭별 Coordinator 연결을 맡는 최상위 Coordinator.
final class AppCoordinator {
  private enum Tab: Int {
    case home
    case aiRoute
    case my
  }

  private let tabBarController: UITabBarController
  private let dependencies: AppDependencies
  private var mainMapCoordinator: MainMapCoordinator?

  init(tabBarController: UITabBarController, dependencies: AppDependencies) {
    self.tabBarController = tabBarController
    self.dependencies = dependencies
  }

  func start() {
    self.configureTabBarItems()

    guard let homeNavigation = self.navigationController(for: .home),
          let mapViewController = homeNavigation.viewControllers.first as? MainMapViewController
    else {
      return
    }

    let coordinator = MainMapCoordinator(
      navigationController: homeNavigation,
      dependencies: self.dependencies
    )
    coordinator.onShowAIRoute = { [weak self] in
      self?.tabBarController.selectedIndex = Tab.aiRoute.rawValue
    }
    coordinator.onShowHome = { [weak self] in
      self?.tabBarController.selectedIndex = Tab.home.rawValue
    }
    coordinator.start(with: mapViewController)
    self.mainMapCoordinator = coordinator
  }

  // MARK: Private

  private func navigationController(for tab: Tab) -> UINavigationController? {
    guard let controllers = self.tabBarController.viewControllers,
          controllers.indices.contains(tab.rawValue)
    else {
      return nil
    }
    return controllers[tab.rawValue] as? UINavigationController
  }

  private func configureTabBarItems() {
    let items: [(Tab, String, String, String)] = [
      (.home, "홈", "map", "map.fill"),
      (.aiRoute, "AI 루트", "sparkles", "sparkles"),
      (.my, "마이", "person", "person.fill")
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
