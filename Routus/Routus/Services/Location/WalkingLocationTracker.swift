import CoreLocation
import Foundation

/// 안내 중 반복 측정한 기기 위치를 전달한다.
protocol WalkingLocationTracking: AnyObject {
  /// 위치 추적을 시작한다.
  ///
  /// - Parameter receive: 좌표, 수평 오차(미터), 측정 시각 또는 실패를 전달한다.
  func start(_ receive: @escaping (Result<WalkingFix, LocationError>) -> Void)

  /// 진행 중인 측정과 결과 전달을 중단한다.
  func stop()
}

/// 안내 중 한 번 측정한 위치와 신뢰도다.
nonisolated struct WalkingFix {
  /// 측정한 좌표다.
  let coordinate: Coordinate
  /// 수평 오차 반경(미터)이다.
  let accuracy: Double
  /// 측정 시각이다.
  let date: Date

  #if DEBUG
  /// 기기가 제공한 이동 속도(미터/초)다. 측정할 수 없으면 nil이다.
  var speed: Double?
  #endif
}

/// 단발성 위치 요청과 독립적으로 도보 안내 중에만 위치를 수신한다.
final class WalkingLocationTracker: NSObject, WalkingLocationTracking {
  /// 안내마다 새로 만들어 이전 안내의 응답을 구분한다.
  private var manager: CLLocationManager?
  /// 현재 안내의 위치 수신 함수다.
  private var receive: ((Result<WalkingFix, LocationError>) -> Void)?
  /// 중복되거나 순서가 뒤바뀐 위치를 걸러내는 기준 시각이다.
  private var lastDate = Date.distantPast

  /// 새로운 위치 측정을 시작한다.
  ///
  /// - Parameter receive: 위치나 권한 오류를 받을 함수다.
  func start(_ receive: @escaping (Result<WalkingFix, LocationError>) -> Void) {
    guard self.manager == nil else { return }
    /// 도보 이동에 맞춘 전경 전용 위치 관리자다.
    let manager = CLLocationManager()
    self.manager = manager
    self.receive = receive
    self.lastDate = Date()
    manager.activityType = .fitness
    manager.desiredAccuracy = kCLLocationAccuracyBest
    manager.delegate = self
    manager.startUpdatingLocation()
  }

  /// 위치 수신을 중지하고 이전 안내에 대한 참조를 해제한다.
  func stop() {
    self.manager?.stopUpdatingLocation()
    self.manager?.delegate = nil
    self.manager = nil
    self.receive = nil
  }
}

/// 현재 안내의 최신 위치와 권한 변경만 전달한다.
extension WalkingLocationTracker: CLLocationManagerDelegate {
  /// 오래되거나 유효하지 않은 좌표는 지도에 전달하지 않는다.
  ///
  /// - Parameters:
  ///   - manager: 측정한 위치 관리자다.
  ///   - locations: 수신한 위치 목록이다.
  nonisolated func locationManager(
    _ manager: CLLocationManager,
    didUpdateLocations locations: [CLLocation]
  ) {
    guard let point = locations.last else { return }
    Task { @MainActor in
      guard manager === self.manager, point.timestamp > self.lastDate,
        abs(point.timestamp.timeIntervalSinceNow) < 10, point.horizontalAccuracy >= 0,
        CLLocationCoordinate2DIsValid(point.coordinate) else { return }
      self.lastDate = point.timestamp
      /// 지도와 진행률 계산에 전달할 위치다.
      let fix = WalkingFix(
        coordinate: Coordinate(
          latitude: point.coordinate.latitude,
          longitude: point.coordinate.longitude
        ),
        accuracy: point.horizontalAccuracy,
        date: point.timestamp
      )
      #if DEBUG
      /// 측정할 수 없는 속도는 정지 상태와 구분한다.
      var measured = fix
      if point.speed >= 0 && point.speed.isFinite { measured.speed = point.speed }
      self.receive?(.success(measured))
      #else
      self.receive?(.success(fix))
      #endif
    }
  }

  /// 사용 중 권한이 해제되면 측정을 중단한다.
  ///
  /// - Parameter manager: 권한이 바뀐 관리자다.
  nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
    Task { @MainActor in
      guard manager === self.manager else { return }
      switch manager.authorizationStatus {
      case .denied, .restricted:
        self.receive?(.failure(manager.authorizationStatus == .denied ? .denied : .restricted))
        self.stop()
      default:
        break
      }
    }
  }

  /// 일시적인 위치 오류는 다음 측정에서 회복할 수 있도록 알린다.
  ///
  /// - Parameters:
  ///   - manager: 위치 관리자다.
  ///   - error: 위치 측정 오류다.
  nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
    Task { @MainActor in
      guard manager === self.manager else { return }
      self.receive?(.failure((error as? CLError)?.code == .denied ? .denied : .unavailable))
    }
  }
}
