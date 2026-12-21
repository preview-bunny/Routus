import CoreLocation
import Foundation

/// 위치 권한 응답과 좌표 전달 시점을 직접 지정할 수 있는 서비스다.
private final class LocationStub {
  /// 상세가 표시될 때 모의로 지정할 기기 권한이다.
  var authorizationStatus: CLAuthorizationStatus = .notDetermined
  /// 권한 상태가 바뀔 때 호출할 동작이다.
  var onAuthorizationChange: ((CLAuthorizationStatus) -> Void)?

  /// 아직 완료하지 않은 위치 요청이다.
  var pending: [CheckedContinuation<Coordinate, Error>] = []
  /// 중복 조회를 검출하기 위한 호출 횟수다.
  var count = 0
}

/// 상세 진입만으로 시스템 권한 창을 열지 않는지 확인한다.
extension LocationStub: LocationAuthorizing {
  /// 버튼을 누르기 전에 권한 요청을 시도하면 검사를 실패시킨다.
  func requestWhenInUseAuthorizationIfNeeded() {
    preconditionFailure("상세에서 미리 권한 요청")
  }
}

/// 취소 후에도 기기가 응답할 수 있도록 모의 위치 요청을 보관한다.
extension LocationStub: LocationService {
  /// 테스트에서 결과를 전달할 때까지 기다린다.
  ///
  /// - Returns: 테스트가 지정한 출발지다.
  /// - Throws: 권한 거부나 위치 확인 실패를 재현하면 오류를 전달한다.
  func currentCoordinate() async throws -> Coordinate {
    self.count += 1
    return try await withCheckedThrowingContinuation { self.pending.append($0) }
  }
}

/// 상세 화면에서 출발지를 확인하는 동안의 입력과 취소 동작을 검증한다.
@main
private enum Checks {
  /// 비동기 상태가 바뀌지 않으면 무한 대기 대신 검사를 실패시킨다.
  ///
  /// - Parameter ready: 기다리는 상태가 되었는지 알려 주는 조건이다.
  static func wait(until ready: () -> Bool) async {
    /// 상태 변경을 기다릴 마지막 시각이다.
    let deadline = ContinuousClock.now + .seconds(3)
    while !ready() {
      precondition(.now < deadline, "위치 확인 상태 변경 시간 초과")

      await Task.yield()
    }
  }

  /// 권한이 있는 상세에서만 위치를 준비하고 길찾기 버튼은 계속 사용할 수 있어야 한다.
  static func checkPreparation() async {
    /// 권한과 응답 시점을 제어할 서비스다.
    let service = LocationStub()
    /// 화면이 보이는 동안 위치 확인을 관리하는 요청이다.
    let request = WalkingOriginRequest()
    for status in [CLAuthorizationStatus.notDetermined, .denied, .restricted] {
      service.authorizationStatus = status
      request.prepare(using: service)
      request.beginPress(using: service) { _ in preconditionFailure("권한 없는 경로 조회") }

      await Task.yield()

      precondition(service.count == 0 && !request.isChecking)
      request.cancel()
    }

    service.authorizationStatus = .authorizedAlways
    request.prepare(using: service)
    request.prepare(using: service)
    await self.wait { !service.pending.isEmpty }
    precondition(service.count == 1 && !request.isChecking)
    request.cancel()
    service.pending.removeFirst().resume(throwing: LocationError.unavailable)
    request.beginPress(using: service) { _ in preconditionFailure("취소한 터치로 경로 조회") }
    await self.wait { !service.pending.isEmpty }
    request.cancelPress()
    service.pending.removeFirst().resume(returning: Coordinate(latitude: 37.54, longitude: 127.05))

    await Task.yield()

    print("✅ 길찾기 터치 취소 후 도착한 위치 무시")
    print("✅ 위치 권한 확인 후 한 번만 준비하고 길찾기 버튼 유지")
  }

  /// 위치 확인 실패와 재시도, 중복 입력, 화면 이탈 후 늦은 응답을 검사한다.
  ///
  /// - Throws: 경로 재시도에서 예상하지 않은 오류가 발생하면 전달한다.
  static func main() async throws {
    await self.checkPreparation()

    try await checkPreviewRetry()

    try await checkEndpointSelection()

    /// 기기 대신 위치를 제공하는 서비스다.
    let service = LocationStub()
    /// 상세 화면이 보유한 출발지 요청이다.
    let request = WalkingOriginRequest()
    /// 실제로 화면에 전달된 결과다.
    var results: [Result<Coordinate, LocationError>] = []
    /// 성공 시 전달할 출발 좌표다.
    let point = Coordinate(latitude: 37.54, longitude: 127.05)

    for error in [LocationError.denied, .restricted, .unavailable] {
      request.start(using: service) { results.append($0) }
      request.start(using: service) { _ in preconditionFailure("중복 실행") }
      await self.wait { !service.pending.isEmpty }
      precondition(request.isChecking && service.pending.count == 1)
      service.pending.removeFirst().resume(throwing: error)
      await self.wait { !request.isChecking }
      precondition(results == [.failure(error)])
      results.removeAll()
    }
    precondition(service.count == 3)
    print("✅ 권한 거부·제한, 위치 확인 실패와 중복 입력 차단")

    request.start(using: service) { results.append($0) }
    await self.wait { !service.pending.isEmpty }
    service.pending.removeFirst().resume(returning: point)
    await self.wait { !request.isChecking }
    precondition(results == [.success(point)])
    print("✅ 재시도 성공 후 출발 좌표 전달")

    results.removeAll()
    /// 이전 요청의 완료 동작이 해제될 때까지 기다릴 표식이다.
    weak var pending: NSObject?

    do {
      /// 이전 요청의 완료 동작만 보관하는 객체다.
      let marker = NSObject()
      pending = marker
      request.start(using: service) { [marker] result in
        withExtendedLifetime(marker) { results.append(result) }
      }
    }

    await self.wait { !service.pending.isEmpty }
    request.cancel()
    precondition(!request.isChecking)
    request.start(using: service) { results.append($0) }
    await self.wait { service.pending.count == 2 }
    service.pending.removeFirst().resume(returning: point)
    await self.wait { pending == nil }
    precondition(request.isChecking && results.isEmpty)
    service.pending.removeFirst().resume(throwing: LocationError.unavailable)
    await self.wait { !request.isChecking }
    precondition(results == [.failure(.unavailable)])
    print("✅ 화면 이탈 후 지연 응답 무시와 새 요청 유지")
  }
}
