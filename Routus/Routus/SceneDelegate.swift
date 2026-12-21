//
//  SceneDelegate.swift
//  Routus
//
//  Created by Yang on 12/9/26.
//

import UIKit

/// 앱 장면의 생명주기를 관리하고 첫 화면에 Coordinator를 연결한다.
class SceneDelegate: UIResponder, UIWindowSceneDelegate {

  /// 앱 창. Main.storyboard가 만든다.
  var window: UIWindow?
  /// 앱 전체 화면 구성을 맡는 최상위 Coordinator.
  private var appCoordinator: AppCoordinator?

  /// 장면이 연결되면 탭 바에 최상위 Coordinator를 연결한다.
  ///
  /// - Parameters:
  ///   - scene: 연결되거나 백그라운드로 가는 장면.
  ///   - session: 장면 세션.
  ///   - connectionOptions: 장면 연결 옵션.
  func scene(
    _ scene: UIScene,
    willConnectTo session: UISceneSession,
    options connectionOptions: UIScene.ConnectionOptions
  ) {
    // 지도 연결 전에도 알림을 보관해 첫 화면에서 현재 활동과 대조한다.
    if let response = connectionOptions.notificationResponse {
      (UIApplication.shared.delegate as? AppDelegate)?.receiveActivityResponse(response)
    }

    // Main.storyboard가 만든 탭 바 컨트롤러에 Coordinator와 서비스를 연결한다.
    guard let windowScene = scene as? UIWindowScene,
          let storyboardWindow = self.window,
          let tabBarController = storyboardWindow.rootViewController as? UITabBarController
    else {
      return
    }
    /// 탭 바에 연결할 최상위 Coordinator.
    let coordinator = AppCoordinator(
      tabBarController: tabBarController,
      dependencies: AppDependencies()
    )
    coordinator.start()
    self.appCoordinator = coordinator

    /// 중간 높이의 시트 밖에 있는 지도에 터치를 전달하는 창이다.
    let window = BottomSheetWindow(windowScene: windowScene)
    storyboardWindow.isHidden = true
    storyboardWindow.rootViewController = nil
    window.rootViewController = tabBarController
    MyPagePreferences.apply(to: window)
    self.window = window
    window.makeKeyAndVisible()
  }

  /// 앱이 백그라운드로 가기 전에 Core Data 변경 사항을 저장한다.
  ///
  /// - Parameter scene: 연결되거나 백그라운드로 가는 장면.
  func sceneDidEnterBackground(_ scene: UIScene) {
    // Save changes in the application's managed object context when the application
    // transitions to the background.
    (UIApplication.shared.delegate as? AppDelegate)?.saveContext()
  }

}
