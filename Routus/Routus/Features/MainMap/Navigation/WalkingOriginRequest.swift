import CoreLocation
import Foundation

/// 상세 화면에서 도보 출발지를 한 번에 하나만 확인한다.
@MainActor
final class WalkingOriginRequest {
  /// 상세 화면을 벗어날 때 취소할 위치 확인 작업이다.
  private var task: Task<Void, Never>?

  /// 상세 화면이 보일 때 권한이 있는 기기에서만 진행하는 위치 준비 작업이다.
  private var preparation: Task<Void, Never>?

  /// 추천 상세에서 손가락을 뗄 때까지 진행할 출발지 확인이다.
  private var pressTask: Task<Void, Never>?
  /// 버튼을 누른 순간의 좌표로 시작한 경로 조회다.
  private var pressedPreview: WalkingRoutePreview?

  /// 위치를 기다리는 동안 중복 입력을 막는다.
  var isChecking: Bool {
    return self.task != nil
  }

  /// 위치 권한이 있는 경우에만 버튼을 누르는 동안 길찾기를 준비한다.
  ///
  /// - Parameters:
  ///   - service: 지도와 상세가 공유하는 위치 서비스다.
  ///   - prepare: 실제 위치를 확인한 뒤 경로 조회를 시작하는 동작이다.
  func beginPress(
    using service: LocationService,
    prepare: @escaping (Coordinate) -> WalkingRoutePreview
  ) {
    guard
      !self.isChecking,
      self.pressTask == nil,
      let authorization = service as? LocationAuthorizing
    else {
      return
    }

    self.pressTask = Task { [weak self] in
      guard
        !Task.isCancelled,
        Self.canPrepare(authorization),
        let origin = try? await service.currentCoordinate(),
        !Task.isCancelled,
        Self.canPrepare(authorization),
        let self
      else {
        return
      }

      self.pressedPreview = prepare(origin)
    }
  }

  /// 탭 확정 시 다시 확인한 두 지점에 일치하는 요청만 화면에 넘긴다.
  ///
  /// - Parameter entry: 탭 확정 시의 출발지와 도착지다.
  /// - Returns: 같은 장소와 좌표로 시작한 도보 조회가 있을 때만 반환한다.
  func takePreview(for entry: WalkingRouteEntry) -> WalkingRoutePreview? {
    defer { self.cancelPress() }
    guard
      let preview = self.pressedPreview,
      let previous = preview.entry,
      previous.origin == entry.origin,
      previous.destination.id == entry.destination.id,
      previous.destination.coordinate == entry.destination.coordinate
    else {
      return nil
    }

    self.pressedPreview = nil
    return preview
  }

  /// 터치 취소나 화면 이탈 시 아직 전달하지 않은 경로만 취소한다.
  func cancelPress() {
    self.pressTask?.cancel()
    self.pressTask = nil
    self.pressedPreview?.cancelPreparation()
    self.pressedPreview = nil
  }

  /// 사전 준비가 권한 요청을 띄우지 않도록 현재 허용 상태를 확인한다.
  ///
  /// - Parameter authorization: 기기 권한을 제공하는 서비스다.
  /// - Returns: 위치 권한이 이미 허용된 경우에만 참이다.
  private static func canPrepare(_ authorization: LocationAuthorizing) -> Bool {
    /// 버튼을 누르기 전에 시스템 팝업 없이 확인한 권한이다.
    let status = authorization.authorizationStatus
    #if os(iOS)
    return status == .authorizedAlways || status == .authorizedWhenInUse
    #else
    return status == .authorizedAlways
    #endif
  }

  /// 위치 권한이 있으면 상세를 보는 동안 위치 서비스의 최근 좌표를 갱신한다.
  ///
  /// 버튼을 누를 때는 서비스가 권한과 좌표의 정확도, 유효 시간을 다시 확인한다.
  ///
  /// - Parameter service: 실제 출발지 확인에도 사용할 위치 서비스다.
  func prepare(using service: LocationService) {
    guard
      self.preparation == nil,
      !self.isChecking,
      let authorization = service as? LocationAuthorizing
    else {
      return
    }

    self.preparation = Task {
      guard !Task.isCancelled, Self.canPrepare(authorization) else { return }

      // 미리 위치를 얻지 못해도 길찾기를 시작할 때 다시 요청할 수 있다.
      _ = try? await service.currentCoordinate()
    }
  }

  /// 현재 위치를 확인하고 취소되지 않은 요청에만 결과를 전달한다.
  ///
  /// - Parameters:
  ///   - service: 위치 권한과 기기 좌표를 확인할 서비스다.
  ///   - completion: 확인한 출발지 또는 위치 오류를 처리할 동작이다.
  func start(
    using service: LocationService,
    completion: @escaping (Result<Coordinate, LocationError>) -> Void
  ) {
    guard !self.isChecking else { return }

    self.task = Task { [weak self] in
      guard !Task.isCancelled else { return }

      /// 상세에서 처리할 위치 확인 결과다.
      let result: Result<Coordinate, LocationError>

      do {
        result = .success(try await service.currentCoordinate())
      } catch {
        result = .failure(error as? LocationError ?? .unavailable)
      }

      guard let self, !Task.isCancelled else { return }

      self.task = nil
      defer { self.cancelPress() }
      completion(result)
    }
  }

  /// 이전 요청이 늦게 완료되어도 화면 전환이나 경고를 발생시키지 않는다.
  func cancel() {
    self.cancelPress()
    self.preparation?.cancel()
    self.preparation = nil
    self.task?.cancel()
    self.task = nil
  }
}
