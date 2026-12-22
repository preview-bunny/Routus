//
//  AppDelegate.swift
//  Routus
//
//  Created by Yang on 12/9/26.
//

import CoreData
import UIKit
import UserNotifications

/// 앱 실행과 화면 세션, Core Data 저장을 관리한다.
@main
final class AppDelegate: UIResponder {
  /// 지도 준비를 기다리는 알림의 실행 ID다.
  var pendingActivityID: UUID?
  /// 장면 연결과 알림 센터가 같은 알림을 전달해도 한 번만 연다.
  private var lastActivityNotification: (id: UUID, date: Date)?
  /// 알림을 눌렀을 때 현재 진행 상태를 다시 확인할 지도다.
  weak var activityMap: MainMapCoordinator?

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

/// 앱 실행과 화면 세션 구성을 처리한다.
extension AppDelegate: UIApplicationDelegate {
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
    UNUserNotificationCenter.current().delegate = self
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
}

/// 활동 알림을 누른 경우에만 실행 ID를 지도에 전달한다.
extension AppDelegate: UNUserNotificationCenterDelegate {
  /// 앱이 열려 있을 때 현재 실행의 알림만 한 번 표시한다.
  ///
  /// - Parameters:
  ///   - center: 기기 알림 센터다.
  ///   - notification: 지금 전달되는 알림이다.
  /// - Returns: 현재 활동과 개발 빌드의 테스트 알림에 배너와 소리를 사용한다.
  func userNotificationCenter(
    _ center: UNUserNotificationCenter,
    willPresent notification: UNNotification
  ) async -> UNNotificationPresentationOptions {
    #if DEBUG
    if notification.request.identifier == DebugReminder.identifier {
      return [.banner, .sound]
    }
    #endif
    guard
      let active = try? FileActivityStore.shared.get().activeExecution(),
      active.reminder.identifier == notification.request.identifier
    else {
      return []
    }

    return [.banner, .sound]
  }

  /// 앱이 닫혀 있었다면 지도가 연결될 때까지 실행 ID만 보관한다.
  ///
  /// - Parameters:
  ///   - center: 기기 알림 센터다.
  ///   - response: 알림을 연 사용자의 응답이다.
  func userNotificationCenter(
    _ center: UNUserNotificationCenter,
    didReceive response: UNNotificationResponse
  ) async {
    self.openActivityNotification(response)
  }

  /// 실행 중이거나 새 장면으로 시작할 때 동일한 알림 검증을 적용한다.
  ///
  /// - Parameter response: 사용자가 기기에서 선택한 알림이다.
  func openActivityNotification(_ response: UNNotificationResponse) {
    guard response.actionIdentifier == UNNotificationDefaultActionIdentifier else { return }

    self.receiveActivityTap(
      request: response.notification.request,
      deliveredAt: response.notification.date
    )
  }

  /// 실제 활동 요청만 지도에 전달하고 같은 전달 시각의 중복 호출을 무시한다.
  ///
  /// - Parameters:
  ///   - request: 실행 식별자와 활동 정보를 담은 요청이다.
  ///   - deliveredAt: 기기에 알림이 도착한 시각이다.
  func receiveActivityTap(request: UNNotificationRequest, deliveredAt: Date) {
    guard
      let raw = request.content.userInfo[ActivityReminder.executionIDKey] as? String,
      let id = UUID(uuidString: raw),
      request.identifier == ActivityReminder.identifier(for: id),
      self.lastActivityNotification?.id != id || self.lastActivityNotification?.date != deliveredAt
    else {
      return
    }

    self.lastActivityNotification = (id, deliveredAt)
    self.pendingActivityID = id
    self.activityMap?.openPendingActivity()
  }
}
