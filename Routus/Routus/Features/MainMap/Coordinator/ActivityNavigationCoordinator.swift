import UIKit

/// 진행 카드에서 저장된 활동을 관리하고 실제 안내 전 일정 변경을 확인한다.
@MainActor
final class ActivityNavigationCoordinator {
  /// 활동 결정과 편집에서 공유하는 상태다.
  let model: ActivityNavigationModel
  /// 진행 카드에서 길찾기를 요청할 때 실제 위치를 확인한다.
  var location: LocationService?
  /// 지도에서 현재 위치를 확인한 후 길찾기 화면을 연다.
  var onRoute: ((WalkingRouteEntry) -> Void)?
  /// 입장이나 마감 조건이 맞지 않으면 추천 조건으로 돌아간다.
  var onFindShorter: (() -> Void)?
  /// 진행 카드를 표시하는 홈 화면이다.
  private weak var map: MainMapViewController?
  /// 완료 확인을 한 실행에 한 번만 자동으로 연다.
  private let review: ActivityReviewCoordinator

  /// 저장이 끝나면 완료 화면을 닫고 같은 알림 대기열에서 해당 실행의 예약만 정리한다.
  ///
  /// 기기 권한 확인이나 기존 등록이 끝나지 않아도 저장 성공을 즉시 알릴 수 있도록
  /// 예약 정리는 화면 수명과 분리한다.
  ///
  /// - Parameters:
  ///   - map: 진행 카드를 표시할 화면이다.
  ///   - model: 활동과 알림의 상태를 관리한다.
  init(map: MainMapViewController, model: ActivityNavigationModel) {
    self.map = map
    self.model = model

    self.review = ActivityReviewCoordinator(
      store: model.store,
      cancelReminder: { [notifications = model.notifications] id in
        Task { await notifications.cancel(executionID: id) }
      },
      didFinish: { [weak map] _ in map?.refreshActivity() }
    )

    model.onChange = { [weak map] in map?.refreshActivity() }

    Task { [weak map] in
      do {
        try await model.reconcile(at: Date())
      } catch {
        guard
          let map,
          map.viewIfLoaded?.window != nil,
          map.presentedViewController == nil
        else {
          return
        }

        map.showRoutusMessage("알림 상태를 복원하지 못했어요. 진행 카드에서 확인해 주세요.")
      }
    }
  }

  /// 안내 중에는 확인창을 띄우거나 활동을 자동 완료하지 않는다.
  func restoreIfNeeded() {
    guard
      let map = self.map,
      !map.viewModel.isRouteActive,
      map.presentedViewController == nil
    else {
      return
    }

    do {
      try self.review.askIfOverdue(from: map, at: Date())
    } catch {
      map.showRoutusMessage("진행 중인 활동을 확인하지 못했어요.")
    }
  }

  /// 진행 카드에서 알림 편집과 길찾기, 완료·취소를 선택한다.
  func showMenu() {
    guard
      let map = self.map,
      let active = self.model.store.activeExecution(),
      map.presentedViewController == nil
    else {
      return
    }

    /// 실행 이름과 시각을 먼저 읽을 수 있는 관리 메뉴다.
    let alert = UIAlertController(
      title: active.activityName,
      message: active.progressText,
      preferredStyle: .alert
    )

    alert.addAction(UIAlertAction(title: "길찾기", style: .default) { [weak self] _ in
      self?.startRoute(active)
    })
    if active.reminder.status == "denied" {
      alert.addAction(UIAlertAction(title: "알림 권한 설정 열기", style: .default) { _ in
        /// 권한을 허용한 뒤에도 예약은 사용자가 직접 변경한다.
        let path = UIApplication.openNotificationSettingsURLString
        guard let url = URL(string: path) else { return }

        UIApplication.shared.open(url)
      })
    }

    /// 예약 실패와 권한 거부 상태를 구분한다.
    let title = active.reminder.status == "failed" ? "알림 다시 시도" : "알림 변경"
    alert.addAction(UIAlertAction(title: title, style: .default) { [weak self] _ in
      guard let self, self.model.store.activeExecution() == active else { return }

      /// 신규 결정과 같은 스토리보드의 편집 모드다.
      let screen: ActivityDecisionViewController = UIStoryboard(
        name: "ActivityDecision",
        bundle: nil
      )
        .instantiateViewController(identifier: "ActivityDecision")

      do {
        screen.viewModel = try self.model.settings(for: active)
        map.present(screen, animated: true)
      } catch {
        map.showRoutusMessage("알림 설정을 열지 못했어요.")
      }
    })
    alert.addAction(UIAlertAction(title: "활동 완료 또는 취소", style: .default) {
      [weak self] _ in
      self?.showReview(active)
    })
    alert.addAction(UIAlertAction(title: "닫기", style: .cancel))
    map.present(alert, animated: true)
  }

  /// 저장된 실행 ID를 다시 확인한 후 완료 또는 취소 화면을 연다.
  ///
  /// - Parameters:
  ///   - active: 사용자가 선택한 진행 기록이다.
  ///   - date: 완료 화면을 요청한 시각이다.
  func showReview(_ active: ActivityExecution, at date: Date = Date()) {
    guard let map = self.map else { return }

    do {
      guard let value = try self.review.model(for: active.executionID) else { return }

      /// 완료 정보는 기존 평가 화면에서 직접 입력받는다.
      let screen: ActivityReviewViewController = UIStoryboard(name: "ActivityReview", bundle: nil)
        .instantiateViewController(identifier: "ActivityReview")

      self.review.prepare(screen, with: value, at: date)
      map.present(screen, animated: true)
    } catch {
      map.showRoutusMessage("진행 중인 활동을 확인하지 못했어요.")
    }
  }

  /// 재실행 후에도 이전 출발 좌표를 현재 위치로 간주하지 않는다.
  ///
  /// - Parameter active: 목적지와 실행 ID를 제공하는 활동이다.
  private func startRoute(_ active: ActivityExecution) {
    guard let location = self.location else { return }

    Task { [weak self] in
      do {
        /// 실제로 안내를 시작할 기기 좌표다.
        let origin = try await location.currentCoordinate()

        guard
          let self,
          self.model.store.activeExecution() == active,
          self.map?.presentedViewController == nil
        else {
          return
        }

        /// 재검색 없이 저장한 목적지를 사용한다.
        let place = Place(
          id: active.placeID,
          name: active.placeName,
          category: active.activityType,
          coordinate: active.destination,
          distanceMeters: nil,
          details: nil,
          recommendation: nil
        )

        self.onRoute?(.init(origin: origin, destination: place))
      } catch {
        guard
          let map = self?.map,
          map.viewIfLoaded?.window != nil,
          map.presentedViewController == nil
        else {
          return
        }

        MainMapCoordinator.showWalkingLocationProblem(
          error as? LocationError ?? .unavailable,
          from: map
        ) { [weak self] in self?.startRoute(active) }
      }
    }
  }

  /// 실제 도보 경로의 종료 시각이 달라지면 승인 후에만 안내를 연다.
  ///
  /// - Parameters:
  ///   - active: 안내 시작 요청 시점의 활동이다.
  ///   - origin: 새 출발 좌표다.
  ///   - route: 현재 위치 기준 도보 경로다.
  ///   - editor: 경로 미리보기 화면이다.
  ///   - start: 변경을 적용한 뒤 안내로 이동하는 동작이다.
  func confirm(
    _ active: ActivityExecution,
    origin: Coordinate,
    route: WalkingRoute,
    from editor: UIViewController,
    start: @escaping () -> Void
  ) {
    guard self.model.store.activeExecution() == active else { return }

    switch self.model.review(active, origin: origin, route: route, at: Date()) {
    case .needsRoute:
      editor.showRoutusMessage("도보 경로를 다시 확인해 주세요.")
    case .blocked(let timing):
      self.block(active, timing: timing, from: editor)
    case .ready(let proposal):
      /// 승인을 기다리는 동안 활동이 변경되면 새 안내를 열지 않는다.
      let apply: () -> Void = { [weak self, weak editor] in
        Task { @MainActor in
          guard let self, let editor, editor.viewIfLoaded?.window != nil else { return }

          do {
            /// 저장 직전에 마감을 다시 검사한다.
            let outcome = try await self.model.apply(proposal)

            guard editor.viewIfLoaded?.window != nil else { return }

            switch outcome {
            case .applied:
              start()
            case .blocked(let timing):
              self.block(active, timing: timing, from: editor)
            default:
              editor.showRoutusMessage("활동이 변경됐어요. 다시 확인해 주세요.")
            }
          } catch {
            editor.showRoutusMessage("일정 또는 알림 상태를 저장하지 못했어요.")
          }
        }
      }

      guard
        proposal.requiresConfirmation
      else {
        apply()
        return
      }

      /// 분 단위 표시가 같아도 실제 변경된 초를 구분한다.
      let before = active.schedule.endAt.formatted(date: .omitted, time: .standard)
      /// 실제 도보 시간을 반영한 새 종료 시각이다.
      let after = proposal.updated.timing.endAt.formatted(date: .omitted, time: .standard)

      /// 사용자의 승인 전에는 저장과 예약을 변경하지 않는다.
      let alert = UIAlertController(
        title: "종료 예정 시각을 변경할까요?",
        message: "기존 \(before) → 변경 \(after)\n종료 기준 알림도 함께 조정돼요.",
        preferredStyle: .alert
      )

      alert.addAction(UIAlertAction(title: "기존 계획 유지", style: .cancel) { [weak self] _ in
        do {
          try self?.model.retain(active)
        } catch {
          editor.showRoutusMessage("재확인 상태를 저장하지 못했어요.")
        }
      })
      alert.addAction(UIAlertAction(title: "변경하고 안내 시작", style: .default) { _ in
        apply()
      })
      editor.present(alert, animated: true)
    }
  }

  /// 입장 또는 마감 조건이 맞지 않는 경우 기존 예약을 유지한다.
  ///
  /// - Parameters:
  ///   - active: 원래 진행 중인 실행이다.
  ///   - timing: 변경을 차단한 시간 판정이다.
  ///   - editor: 안내 시작을 요청한 화면이다.
  private func block(
    _ active: ActivityExecution,
    timing: ActivityTiming,
    from editor: UIViewController
  ) {
    do {
      try self.model.retain(active)
    } catch {
      editor.showRoutusMessage("재확인 상태를 저장하지 못했어요.")
      return
    }

    /// 입장 불가와 마감 초과를 구분한다.
    let reason = timing.remainingSeconds < 0
      ? "마감보다 \((-timing.remainingSeconds + 59) / 60)분 늦어요."
      : "방문 가능한 시간에 도착할 수 없어요."

    /// 다른 활동을 찾아도 기존 실행은 교체 전까지 유지한다.
    let alert = UIAlertController(title: reason, message: "기존 알림을 유지해요.", preferredStyle: .alert)
    alert.addAction(UIAlertAction(title: "기존 계획 유지", style: .cancel))
    alert.addAction(UIAlertAction(title: "짧은 활동 찾기", style: .default) { [weak self] _ in
      self?.onFindShorter?()
    })
    editor.present(alert, animated: true)
  }
}

/// 진행 카드에 종료 시각과 실제 예약 상태를 별도로 표시한다.
extension ActivityExecution {
  /// 전달이 끝난 알림을 예약 대기 중으로 표시하지 않는다.
  var progressText: String {
    /// 기기 설정과 무관하게 국내 활동의 서울 시각을 표시한다.
    let clock = DateFormatter()
    clock.timeZone = TimeZone(identifier: "Asia/Seoul")
    clock.dateFormat = "HH:mm"
    /// 예약 처리 결과에 해당하는 문구다.
    let status: String
    switch self.reminder.status {
    case "off": status = "알림 꺼짐"
    case "denied": status = "알림 권한 꺼짐 · 설정 필요"
    case "failed": status = "알림 예약 실패 · 다시 시도"
    case "elapsed": status = "알림 시각 지남"
    case "scheduled":
      if let fire = self.reminder.fireAt, fire > Date() {
        status = "알림 " + clock.string(from: fire)
      } else {
        status = "알림 시각 지남"
      }
    default: status = "알림 확인 중"
    }
    return "종료 예정 " + clock.string(from: self.schedule.endAt) + " · " + status
      + (self.needsReconfirmation ? "\n출발지 기준 재확인 필요" : "")
  }
}
