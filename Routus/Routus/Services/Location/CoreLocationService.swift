import CoreLocation
import Foundation

/// CoreLocation으로 위치 권한과 현재 좌표를 관리한다.
final class CoreLocationService: NSObject, LocationService, LocationAuthorizing {
  /// 이 시간 안에 받은 위치는 다시 요청하지 않고 재사용한다.
  private static let cachedLocationMaxAge: TimeInterval = 30
  private static let requestTimeoutNanoseconds: UInt64 = 10_000_000_000

  private let manager = CLLocationManager()
  private var locationWaiters: [CheckedContinuation<Coordinate, Error>] = []
  private var authorizationWaiters: [CheckedContinuation<Void, Never>] = []
  private var timeoutTask: Task<Void, Never>?

  var onAuthorizationChange: ((CLAuthorizationStatus) -> Void)?

  var authorizationStatus: CLAuthorizationStatus {
    return self.manager.authorizationStatus
  }

  override init() {
    super.init()
    self.manager.delegate = self
    self.manager.desiredAccuracy = kCLLocationAccuracyHundredMeters
  }

  // MARK: LocationAuthorizing

  func requestWhenInUseAuthorizationIfNeeded() {
    guard self.authorizationStatus == .notDetermined else {
      return
    }
    self.manager.requestWhenInUseAuthorization()
  }

  // MARK: LocationService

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

    if let cached = self.manager.location,
       abs(cached.timestamp.timeIntervalSinceNow) < Self.cachedLocationMaxAge {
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

  private func requestAuthorizationAndWait() async {
    await withCheckedContinuation { continuation in
      self.authorizationWaiters.append(continuation)
      if self.authorizationWaiters.count == 1 {
        self.manager.requestWhenInUseAuthorization()
      }
    }
  }

  private func startTimeout() {
    self.timeoutTask?.cancel()
    self.timeoutTask = Task { [weak self] in
      try? await Task.sleep(nanoseconds: Self.requestTimeoutNanoseconds)
      guard !Task.isCancelled else {
        return
      }
      self?.finishLocationRequest(with: .failure(LocationError.unavailable))
    }
  }

  private func finishLocationRequest(with result: Result<Coordinate, Error>) {
    self.timeoutTask?.cancel()
    self.timeoutTask = nil
    let waiters = self.locationWaiters
    self.locationWaiters.removeAll()
    for waiter in waiters {
      waiter.resume(with: result)
    }
  }
}

// MARK: - CLLocationManagerDelegate

extension CoreLocationService: CLLocationManagerDelegate {
  nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
    Task { @MainActor in
      let status = manager.authorizationStatus
      if status != .notDetermined {
        let waiters = self.authorizationWaiters
        self.authorizationWaiters.removeAll()
        waiters.forEach { $0.resume() }
      }
      self.onAuthorizationChange?(status)
    }
  }

  nonisolated func locationManager(
    _ manager: CLLocationManager,
    didUpdateLocations locations: [CLLocation]
  ) {
    guard let location = locations.last else {
      return
    }
    let coordinate = Coordinate(
      latitude: location.coordinate.latitude,
      longitude: location.coordinate.longitude
    )
    Task { @MainActor in
      self.finishLocationRequest(with: .success(coordinate))
    }
  }

  nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
    Task { @MainActor in
      self.finishLocationRequest(with: .failure(LocationError.unavailable))
    }
  }
}
