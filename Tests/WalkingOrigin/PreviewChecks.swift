import Foundation

/// 첫 조회만 실패시키고 매번 사용한 출발지와 도착지를 기록한다.
private actor PreviewService {
  /// 조회 순서대로 보관한 경로의 두 좌표다.
  private(set) var requests: [[Coordinate]] = []
}

/// 실제 서버에 연결하지 않고 재시도 과정을 재현한다.
extension PreviewService: WalkingRouteService {
  /// 첫 요청은 통신 오류를 반환하고 이후에는 두 점을 잇는 경로를 제공한다.
  ///
  /// - Parameters:
  ///   - origin: 요청받은 출발지다.
  ///   - destination: 요청받은 목적지다.
  /// - Returns: 재시도 후 표시할 가상 경로다.
  /// - Throws: 첫 조회에서 통신 오류가 발생한다.
  func route(from origin: Coordinate, to destination: Coordinate) async throws -> WalkingRoute {
    self.requests.append([origin, destination])
    guard
      self.requests.count > 1
    else {
      throw ServiceError.network
    }

    return WalkingRoute(
      coordinates: [origin, destination],
      distanceMeters: 180,
      expectedTravelTimeSeconds: 150
    )
  }
}

/// 화면 전환 중 시작한 요청이 실패해도 같은 좌표로 새 요청을 한 번만 보내는지 검증한다.
///
/// - Throws: 최초 통신 오류 외에 예상하지 않은 오류가 발생하면 실패한다.
func checkPreviewRetry() async throws {
  /// 최초 출발 좌표다.
  let origin = Coordinate(latitude: 37.54, longitude: 127.05)
  /// 재시도 동작을 누를 때 달라진 좌표다.
  let moved = Coordinate(latitude: 37.541, longitude: 127.051)

  /// 최초 조회에서 선택한 장소다.
  let place = Place(
    id: "preview",
    name: "도착지",
    category: "공원",
    coordinate: Coordinate(latitude: 37.542, longitude: 127.052),
    distanceMeters: nil,
    details: nil,
    recommendation: nil
  )

  /// 두 번의 조회에 공통으로 사용하는 경로 상태다.
  let recent = WalkingRoutePreview.RecentWalk()
  /// 최초 길찾기에서 사용하는 미리보기다.
  let preview = WalkingRoutePreview(recent: recent)
  /// 실패 후 재시도 요청을 기록할 서비스다.
  let service = PreviewService()
  /// 상세에서 확정한 좌표로 한 번만 조회한다.
  let entry = WalkingRouteEntry(origin: origin, destination: place)
  preview.prepare(entry, using: service)
  preview.prepare(entry, using: service)
  _ = try await preview.resolveEntry { preconditionFailure("상세 좌표 재조회") }

  do {
    _ = try await preview.load(using: service)

    preconditionFailure("최초 요청이 실패해야 합니다.")
  } catch ServiceError.network {
    precondition(preview.route == nil)
    precondition(recent.route(for: entry) == nil)
  }

  _ = try await preview.resolveEntry { preconditionFailure("재시도 시 위치 재조회") }

  /// 재시도에 성공한 응답이다.
  let route = try await preview.load(using: service)

  /// 두 요청에 동일하게 전달해야 할 좌표 순서다.
  let points = [origin, place.coordinate]

  /// 서비스가 실제 받은 요청 목록이다.
  let requests = await service.requests

  precondition(requests == [points, points] && preview.route == route)
  precondition(preview.entry?.destination == place)

  /// 출발지에서 약 22m 떨어진 기기 위치다.
  let nearby = Coordinate(latitude: 37.5402, longitude: 127.05)

  /// 같은 이름이어도 도착 좌표가 달라진 장소다.
  let changed = Place(
    id: place.id,
    name: place.name,
    category: place.category,
    coordinate: moved,
    distanceMeters: nil,
    details: nil,
    recommendation: nil
  )

  precondition(preview.reusableRoute(from: origin, to: changed) == nil)
  precondition(preview.reusableRoute(from: nearby, to: place) == route)
  precondition(preview.reusableRoute(from: moved, to: place) == nil)
  /// 같은 구간으로 바로 돌아왔을 때 지도에 적용할 경로다.
  let reopened = WalkingRoutePreview(recent: recent)
  reopened.prepare(entry, using: service)
  precondition(reopened.route == route)
  precondition(recent.route(for: entry, at: .now + .seconds(31)) == nil)
  precondition(recent.route(for: WalkingRouteEntry(origin: nearby, destination: place)) == nil)
  precondition(recent.route(for: WalkingRouteEntry(origin: origin, destination: changed)) == nil)
  print("✅ 동일 구간 재진입과 30초 만료, 출발지·도착지 변경 시 재사용 방지")
  precondition(preview.mode == .walking)
  preview.select(.walking)
  precondition(preview.route == route)
  preview.select(.bicycle)
  precondition(preview.route == nil && preview.entry?.origin == origin)
  precondition(preview.entry?.destination == place)
  preview.reset()
  precondition(preview.mode == .bicycle)
  precondition(preview.route == nil && preview.entry == nil)

  /// 입력 변경 후 새롭게 확인한 출발지다.
  let next = try await preview.resolveEntry {
    WalkingRouteEntry(origin: moved, destination: place)
  }

  precondition(next.origin == moved)
  print("✅ 미리보기 실패 후 동일 좌표 재시도와 입력 변경 시 초기화")
}
