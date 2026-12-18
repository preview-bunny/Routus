import CoreLocation
import Foundation

/// 상세 화면에서 도보 출발지를 한 번에 하나만 확인한다.
@MainActor
final class WalkingOriginRequest {
  /// 상세 화면을 벗어날 때 취소할 위치 확인 작업이다.
  private var task: Task<Void, Never>?

  /// 상세 화면이 보일 때 권한이 있는 기기에서만 진행하는 위치 준비 작업이다.
  private var preparation: Task<Void, Never>?

  /// 위치를 기다리는 동안 중복 입력을 막는다.
  var isChecking: Bool {
    return self.task != nil
  }

  /// 위치 권한이 있으면 상세를 보는 동안 위치 서비스의 최근 좌표를 갱신한다.
  ///
  /// 버튼을 누를 때는 서비스가 권한과 좌표의 정확도, 유효 시간을 다시 확인한다.
  ///
  /// - Parameter service: 실제 출발지 확인에도 사용할 위치 서비스다.
  func prepare(using service: LocationService) {
    guard self.preparation == nil, !self.isChecking,
      let authorization = service as? LocationAuthorizing else { return }
    self.preparation = Task {
      guard !Task.isCancelled else { return }
      /// 권한이 결정되지 않았거나 거절된 경우 미리 위치를 요청하지 않는다.
      let status = authorization.authorizationStatus
      #if os(iOS)
      guard status == .authorizedAlways || status == .authorizedWhenInUse else { return }
      #else
      guard status == .authorizedAlways else { return }
      #endif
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
      completion(result)
    }
  }

  /// 이전 요청이 늦게 완료되어도 화면 전환이나 경고를 발생시키지 않는다.
  func cancel() {
    self.preparation?.cancel()
    self.preparation = nil
    self.task?.cancel()
    self.task = nil
  }
}
