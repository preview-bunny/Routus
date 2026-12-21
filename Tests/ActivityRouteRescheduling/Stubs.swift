import Foundation
import UserNotifications

/// 기기에 알림을 보내지 않고 저장과 예약의 순서를 관찰한다.
final class TestCenter {
  /// 저장 또는 예약 실패를 재현한다.
  struct Failure: Error {}

  /// 변경 전후의 기기 예약 시각이다.
  var dates: [String: Date] = [:]
  /// 알림 권한을 허용할지 결정한다.
  var allowed = true
  /// 예약에 실패할지 결정한다.
  var fails = false
  /// 등록 도중 다른 실행이 들어오는 상황을 재현한다.
  var onAdd: (() -> Void)?
}

/// 실제 기기 알림 센터의 입출력을 대체한다.
extension TestCenter: ActivityNotificationCenter {
  /// 테스트가 선택한 권한을 읽는다.
  ///
  /// - Returns: 알림 허용 여부다.
  func authorize() async -> Bool {
    self.allowed
  }

  /// 실행별 한 건만 저장한다.
  ///
  /// - Parameter request: 기기용 일회성 요청이다.
  /// - Throws: 실패를 지정한 경우 등록 오류를 발생시킨다.
  func add(_ request: UNNotificationRequest) async throws {
    if self.fails {
      throw Failure()
    }
    guard
      let trigger = request.trigger as? UNCalendarNotificationTrigger
    else {
      preconditionFailure("달력 알림이 아님")
    }

    self.dates[request.identifier] = trigger.dateComponents.date
    self.onAdd?()
  }

  /// 완료된 실행의 예약을 해제한다.
  ///
  /// - Parameter identifier: 예약 ID다.
  func remove(_ identifier: String) {
    self.dates[identifier] = nil
  }

  /// 남은 예약을 확인한다.
  ///
  /// - Returns: 기기 예약 ID 목록이다.
  func pending() async -> [String] {
    Array(self.dates.keys)
  }
}

/// 기기 위치와 도보 시간을 지정한다.
final class LocationStub {
  /// 실제 도보 출발점이다.
  var origin: Coordinate?
}

/// 위치 미확인과 성공을 재현한다.
extension LocationStub: LocationService {
  /// 모의 기기 좌표를 반환한다.
  ///
  /// - Returns: 지정한 출발점이다.
  /// - Throws: 위치 미확인을 재현하면 오류를 전달한다.
  func currentCoordinate() async throws -> Coordinate {
    guard
      let origin = self.origin
    else {
      throw LocationError.unavailable
    }

    return origin
  }
}

/// 동일한 목적지에 서로 다른 도보 시간을 전달한다.
struct WalkingStub: Sendable {
  /// 재조회할 시간(초)이다.
  let seconds: Int
}

/// 실제 위치 기반 경로 검증기를 통과하는 도보 서비스다.
extension WalkingStub: WalkingRouteService {
  /// 두 좌표를 연결한 모의 도보 경로를 만든다.
  ///
  /// - Parameters:
  ///   - origin: 현재 위치다.
  ///   - destination: 활동 장소다.
  /// - Returns: 지정한 이동 시간을 포함하는 경로다.
  nonisolated func route(
    from origin: Coordinate,
    to destination: Coordinate
  ) async -> WalkingRoute {
    WalkingRoute(
      coordinates: [origin, destination],
      distanceMeters: 350,
      expectedTravelTimeSeconds: self.seconds
    )
  }
}
