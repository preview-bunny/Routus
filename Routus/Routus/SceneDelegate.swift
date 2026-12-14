//
//  SceneDelegate.swift
//  Routus
//
//  Created by Yang on 12/9/26.
//

import UIKit

class SceneDelegate: UIResponder, UIWindowSceneDelegate {

  var window: UIWindow?
  private var appCoordinator: AppCoordinator?

  func scene(
    _ scene: UIScene,
    willConnectTo session: UISceneSession,
    options connectionOptions: UIScene.ConnectionOptions
  ) {
    // Main.storyboard가 만든 탭 바 컨트롤러에 Coordinator와 서비스를 연결한다.
    guard scene is UIWindowScene,
          let tabBarController = self.window?.rootViewController as? UITabBarController
    else {
      return
    }
    let coordinator = AppCoordinator(
      tabBarController: tabBarController,
      dependencies: AppDependencies()
    )
    coordinator.start()
    self.appCoordinator = coordinator
  }

  func sceneDidEnterBackground(_ scene: UIScene) {
    // Save changes in the application's managed object context when the application
    // transitions to the background.
    (UIApplication.shared.delegate as? AppDelegate)?.saveContext()
  }

}
