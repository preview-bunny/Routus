import CoreLocation
import Foundation

/// CoreLocation으로 위치 권한과 현재 좌표를 관리한다.
final class CoreLocationService: NSObject {
  /// 이 시간 안에 받은 위치는 다시 요청하지 않고 재사용한다.
  private static let cachedLocationMaxAge: TimeInterval = 30
  /// 위치 요청을 기다리는 최대 시간이며 단위는 나노초다.
  private static let requestTimeoutNanoseconds: UInt64 = 10_000_000_000

  /// CoreLocation 위치 관리자다.
  private let manager = CLLocationManager()
  /// 위치 결과를 기다리는 호출 목록이다.
  private var locationWaiters: [CheckedContinuation<Coordinate, Error>] = []
  /// 권한 결정을 기다리는 호출 목록이다.
  private var authorizationWaiters: [CheckedContinuation<Void, Never>] = []
  /// 위치 요청 제한 시간을 재는 작업이다.
  private var timeoutTask: Task<Void, Never>?

  /// 위치 권한 상태가 바뀔 때 호출하는 동작이다.
  var onAuthorizationChange: ((CLAuthorizationStatus) -> Void)?

  /// 현재 위치 권한 상태다.
  var authorizationStatus: CLAuthorizationStatus {
    return self.manager.authorizationStatus
  }

  /// 위치 관리자를 설정한다.
  override init() {
    super.init()
    self.manager.delegate = self
    self.manager.desiredAccuracy = kCLLocationAccuracyNearestTenMeters
  }
}

/// 위치 권한 요청을 처리한다.
extension CoreLocationService: LocationAuthorizing {
  /// 권한이 아직 결정되지 않았을 때만 시스템 권한 요청을 띄운다.
  func requestWhenInUseAuthorizationIfNeeded() {
    guard
      self.authorizationStatus == .notDetermined
    else {
      return
    }

    self.manager.requestWhenInUseAuthorization()
  }
}

/// 현재 좌표 요청을 처리한다.
extension CoreLocationService: LocationService {
  /// 권한을 확인하고 현재 위치를 가져온다. 최근 위치가 있으면 재사용한다.
  ///
  /// - Returns: 현재 위치 좌표.
  /// - Throws: 권한이 없으면 `LocationError.denied` 등, 확인에 실패하면 `unavailable`.
  func currentCoordinate() async throws -> Coordinate {
    if self.authorizationStatus == .notDetermined {
      await self.requestAuthorizationAndWait()
    }

    switch self.authorizationStatus {
    case .denied:
      throw LocationError.denied
    case .restricted:
      throw LocationError.restricted
    case .notDetermined:
      throw LocationError.unavailable
    default:
      break
    }

    if
      let cached = self.manager.location,
      (0...30).contains(cached.horizontalAccuracy),
      abs(cached.timestamp.timeIntervalSinceNow) < Self.cachedLocationMaxAge
    {
      return Coordinate(
        latitude: cached.coordinate.latitude,
        longitude: cached.coordinate.longitude
      )
    }

    return try await withCheckedThrowingContinuation { continuation in
      self.locationWaiters.append(continuation)
      if self.locationWaiters.count == 1 {
        self.manager.requestLocation()
        self.startTimeout()
      }
    }
  }

  // MARK: Private

  /// 권한 요청을 띄우고 사용자가 결정할 때까지 기다린다.
  private func requestAuthorizationAndWait() async {
    await withCheckedContinuation { continuation in
      self.authorizationWaiters.append(continuation)
      if self.authorizationWaiters.count == 1 {
        self.manager.requestWhenInUseAuthorization()
      }
    }
  }

  /// 위치 요청이 오래 걸리면 실패로 처리하도록 타이머를 시작한다.
  private func startTimeout() {
    self.timeoutTask?.cancel()
    self.timeoutTask = Task { [weak self] in
      // 대기 취소는 아래에서 작업 상태를 확인해 처리한다.
      try? await Task.sleep(nanoseconds: Self.requestTimeoutNanoseconds)

      guard
        !Task.isCancelled
      else {
        return
      }

      self?.finishLocationRequest(with: .failure(LocationError.unavailable))
    }
  }

  /// 기다리던 모든 호출에 위치 결과를 전달하고 타이머를 끝낸다.
  ///
  /// - Parameter result: 위치 확인 결과.
  private func finishLocationRequest(with result: Result<Coordinate, Error>) {
    self.timeoutTask?.cancel()
    self.timeoutTask = nil
    /// 결과를 받을 대기 호출 목록이다.
    let waiters = self.locationWaiters
    self.locationWaiters.removeAll()
    for waiter in waiters {
      waiter.resume(with: result)
    }
  }
}

// MARK: - CLLocationManagerDelegate

/// CoreLocation의 권한 변경과 위치 갱신 결과를 처리한다.
extension CoreLocationService: CLLocationManagerDelegate {
  /// 권한 결정을 기다리던 호출을 깨우고 변경을 알린다.
  ///
  /// - Parameter manager: 이벤트를 보낸 위치 관리자.
  nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
    Task { @MainActor in
      /// 바뀐 위치 권한 상태다.
      let status = manager.authorizationStatus
      if status != .notDetermined {
        /// 권한 결정을 기다리던 호출 목록이다.
        let waiters = self.authorizationWaiters
        self.authorizationWaiters.removeAll()
        waiters.forEach { $0.resume() }
      }
      self.onAuthorizationChange?(status)
    }
  }

  /// 받은 위치를 앱 좌표로 바꿔 기다리던 호출에 전달한다.
  ///
  /// - Parameters:
  ///   - manager: 이벤트를 보낸 위치 관리자.
  ///   - locations: 새로 받은 위치 목록. 마지막이 가장 최신이다.
  nonisolated func locationManager(
    _ manager: CLLocationManager,
    didUpdateLocations locations: [CLLocation]
  ) {
    guard
      let location = locations.last
    else {
      return
    }

    /// 받은 위치를 앱 좌표로 바꾼 값이다.
    let coordinate = Coordinate(
      latitude: location.coordinate.latitude,
      longitude: location.coordinate.longitude
    )

    Task { @MainActor in
      self.finishLocationRequest(with: .success(coordinate))
    }
  }

  /// 위치 확인 실패를 기다리던 호출에 전달한다.
  ///
  /// - Parameters:
  ///   - manager: 이벤트를 보낸 위치 관리자.
  ///   - error: 위치 확인에서 발생한 오류.
  nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
    Task { @MainActor in
      self.finishLocationRequest(with: .failure(LocationError.unavailable))
    }
  }
}
