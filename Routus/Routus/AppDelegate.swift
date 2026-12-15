//
//  AppDelegate.swift
//  Routus
//
//  Created by Yang on 12/9/26.
//

import UIKit
import CoreData

/// 앱 실행과 화면 세션, Core Data 저장을 관리한다.
@main
class AppDelegate: UIResponder, UIApplicationDelegate {
  /// 앱 실행 준비를 마친다.
  ///
  /// - Parameters:
  ///   - application: 실행 중인 앱.
  ///   - launchOptions: 앱이 실행된 이유와 관련 정보.
  /// - Returns: 실행을 계속할 수 있으면 true.
  func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    return true
  }

  // MARK: - UISceneSession Lifecycle

  /// 새 화면 세션에 적용할 기본 구성을 선택한다.
  ///
  /// - Parameters:
  ///   - application: 세션을 요청한 앱.
  ///   - connectingSceneSession: 연결할 화면 세션.
  ///   - options: 세션 연결에 필요한 정보.
  /// - Returns: 연결할 세션의 역할에 맞는 화면 구성.
  func application(
    _ application: UIApplication,
    configurationForConnecting connectingSceneSession: UISceneSession,
    options: UIScene.ConnectionOptions
  ) -> UISceneConfiguration {
    return UISceneConfiguration(
      name: "Default Configuration",
      sessionRole: connectingSceneSession.role
    )
  }

  /// 사용자가 폐기한 화면 세션을 전달받는다.
  ///
  /// 앱이 실행되지 않은 동안 폐기한 세션은 다음 실행 직후에 전달된다.
  ///
  /// - Parameters:
  ///   - application: 세션을 관리하는 앱.
  ///   - sceneSessions: 더 이상 사용하지 않는 화면 세션 집합.
  func application(
    _ application: UIApplication,
    didDiscardSceneSessions sceneSessions: Set<UISceneSession>
  ) {
  }

  // MARK: - Core Data stack

  /// 처음 접근할 때 앱의 영구 저장소를 불러오는 Core Data 컨테이너다.
  lazy var persistentContainer: NSPersistentContainer = {
    /// Routus 데이터 모델에 연결할 컨테이너다.
    let container = NSPersistentContainer(name: "Routus")
    container.loadPersistentStores(
      completionHandler: { (storeDescription, error) in
        if let error = error as NSError? {
          // 저장 경로와 접근 권한, 기기 잠금, 남은 공간, 모델 마이그레이션 오류를 확인한다.
          // 배포 전에는 앱 종료 대신 오류를 복구하는 처리가 필요하다.
          fatalError("Unresolved error \(error), \(error.userInfo)")
        }
      }
    )
    return container
  }()

  // MARK: - Core Data Saving support

  /// 화면에 연결된 데이터에 변경 사항이 있으면 저장한다.
  func saveContext() {
    /// 화면에서 사용하는 데이터 작업 공간이다.
    let context = persistentContainer.viewContext
    if context.hasChanges {
      do {
        try context.save()
      } catch {
        // 배포 전에는 앱 종료 대신 오류를 복구하는 처리가 필요하다.
        /// 저장 실패 원인과 추가 정보를 담은 오류다.
        let nserror = error as NSError
        fatalError("Unresolved error \(nserror), \(nserror.userInfo)")
      }
    }
  }
}
