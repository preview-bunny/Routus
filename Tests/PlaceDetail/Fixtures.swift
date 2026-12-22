import CoreLocation
import UIKit

/// 첫 요청은 실패시키고 재시도는 화면이 닫힐 때까지 보류한다.
final class DetailProtocol: URLProtocol {
  /// 요청 종류별 호출 횟수다.
  @MainActor static var requests: [String: Int] = [:]
  /// 재시도 중 실제로 취소된 경로다.
  @MainActor static var stopped: Set<String> = []

  /// 외부 서버로 나가는 HTTP 요청을 가로챈다.
  ///
  /// - Parameter request: 앱에서 시작한 요청이다.
  /// - Returns: 네트워크 요청이면 참이다.
  override class func canInit(with request: URLRequest) -> Bool {
    return ["https", "http"].contains(request.url?.scheme)
  }

  /// 요청을 변경하지 않는다.
  ///
  /// - Parameter request: 원본 요청이다.
  /// - Returns: 전달받은 요청이다.
  override class func canonicalRequest(for request: URLRequest) -> URLRequest {
    return request
  }

  /// 사진 요청의 재시도 여부를 경로별로 기록한다.
  override func startLoading() {
    Task { @MainActor in
      /// 실제 API 주소나 사용자 검색어를 기록하지 않는다.
      let path = self.request.url?.path ?? ""
      Self.requests[path, default: 0] += 1
      guard Self.requests[path] != 2 else { return }

      self.client?.urlProtocol(self, didFailWithError: URLError(.notConnectedToInternet))
    }
  }

  /// 완료되지 않은 재시도가 취소되면 해당 경로를 기록한다.
  override func stopLoading() {
    Task { @MainActor in
      /// 중단된 요청의 경로다.
      let path = self.request.url?.path ?? ""
      Self.stopped.insert(path)
    }
  }
}

/// 두 상세 화면의 오류와 무응답을 직접 재현하는 지도 대역이다.
final class DetailMap {
  /// 지도 이벤트를 받을 상세 화면이다.
  weak var delegate: MapDisplayingDelegate?
  /// 확대를 사용하지 않는 테스트 범위다.
  let zoomRange = 0...0
  /// 마지막으로 전달받은 지도 내용이다.
  var content = MapContent()
  /// 일반 상세의 장소 중심을 검사할 카메라다.
  private(set) var camera: MapCamera?
  /// 화면을 나갈 때 지도 일시정지를 확인한다.
  var active = false

  /// 재시도에서 같은 지도를 한 번만 다시 연결했는지 확인한다.
  private(set) var attachments = 0
  /// 지도 재연결 없이 표시 영역만 다시 그린 횟수다.
  private(set) var refreshCount = 0
}

/// 장소 상세 테스트에서 지도 표시 동작을 대신한다.
extension DetailMap: MapDisplaying {
  /// 스크롤 후 지도 갱신 요청을 기록한다.
  func refreshVisibleMap() {
    self.refreshCount += 1
  }

  /// 실제 지도는 그리지 않고 연결 횟수만 기록한다.
  ///
  /// - Parameter view: 미니 지도 컨테이너다.
  func attach(to view: UIView) {
    self.attachments += 1
  }

  /// 표시할 마커를 보관한다.
  ///
  /// - Parameter content: 지도 표시 정보다.
  func apply(_ content: MapContent) {
    self.content = content
  }

  /// 활성 상태를 기록한다.
  ///
  /// - Parameter isActive: 지도를 표시 중이면 참이다.
  func setActive(_ isActive: Bool) {
    self.active = isActive
  }

  /// 마지막 위치를 기록한다.
  ///
  /// - Parameters:
  ///   - camera: 목표 위치다.
  ///   - animated: 애니메이션 여부다.
  func moveCamera(to camera: MapCamera, animated: Bool) {
    self.camera = camera
  }

  /// 경로 맞춤은 생략한다.
  ///
  /// - Parameter viewport: 표시할 경로 영역이다.
  func fit(_ viewport: WalkingViewport) {}
}

/// 현재 위치와 경로를 고정해 네트워크나 센서 없이 활동 결정을 검증한다.
final class DecisionLocation {}

/// 센서 없이 고정 좌표를 반환한다.
extension DecisionLocation: LocationService {
  /// 테스트용 기기 위치를 제공한다.
  ///
  /// - Returns: 추천 목적지와 구별되는 기기 출발 좌표다.
  /// - Throws: 실제 센서 대신 고정 위치를 사용하므로 실패하지 않는다.
  func currentCoordinate() async throws -> Coordinate {
    Coordinate(latitude: 37.541, longitude: 127.05)
  }
}

/// 검색 예상 시간과 다른 도보 시간을 반환한다.
nonisolated struct DecisionRoute {}

/// 실제 이동 시간을 대신할 고정 경로를 제공한다.
nonisolated extension DecisionRoute: WalkingRouteService {
  /// 조회된 실제 도보 시간이 일정에 반영되는지 검사할 경로를 만든다.
  ///
  /// - Parameters:
  ///   - origin: 테스트 기기 위치다.
  ///   - destination: 선택한 장소다.
  /// - Returns: 7분짜리 테스트 경로다.
  /// - Throws: 테스트 경로는 항상 성공한다.
  func route(from origin: Coordinate, to destination: Coordinate) async throws -> WalkingRoute {
    WalkingRoute(
      coordinates: [origin, destination],
      distanceMeters: 450,
      expectedTravelTimeSeconds: 420
    )
  }
}

/// 시뮬레이터에서는 실제 위치 권한을 요청하지 않는다.
extension DecisionLocation: LocationAuthorizing {
  /// 기기 권한을 이미 허용한 탐색 상태다.
  var authorizationStatus: CLAuthorizationStatus { .authorizedWhenInUse }
  /// 테스트 중 권한은 변하지 않는다.
  var onAuthorizationChange: ((CLAuthorizationStatus) -> Void)? {
    get { nil }
    set {}
  }

  /// 시스템 위치 권한 창을 생략한다.
  func requestWhenInUseAuthorizationIfNeeded() {}
}

/// 활동 기록을 저장한 뒤 기기 알림 취소만 늦는 상황을 만든다.
@MainActor
final class DelayedReminderCancellation {
  /// 중복 요청과 다른 활동의 예약 삭제를 검사할 실행 ID 목록이다.
  private(set) var cancelledIDs: [UUID] = []
  /// 완료 화면이 닫힌 뒤 취소 작업을 끝내는 대기 지점이다.
  private var pending: CheckedContinuation<Void, Never>?

  /// 화면 검사 종료 시 대기 중인 취소 작업을 해제한다.
  func resume() {
    self.pending?.resume()
    self.pending = nil
  }
}

/// 실제 알림 권한이나 기기 예약을 변경하지 않는 테스트 서비스다.
extension DelayedReminderCancellation: ActivityNotificationService {
  /// 이 검사는 알림을 끈 활동의 완료만 다룬다.
  ///
  /// - Parameters:
  ///   - reminder: 사용자가 선택한 예약이다.
  ///   - executionID: 예약을 요청한 실행 ID다.
  /// - Returns: 실제 알림을 등록하지 않았음을 나타낸다.
  func schedule(_ reminder: ActivityReminder, executionID: UUID) async -> ReminderStatus {
    return .off
  }

  /// 완료 화면이 닫힐 때까지 첫 취소 응답을 보류한다.
  ///
  /// - Parameter executionID: 정리를 요청한 실행 ID다.
  @MainActor
  func cancel(executionID: UUID) async {
    self.cancelledIDs.append(executionID)

    guard self.cancelledIDs.count == 1 else { return }

    await withCheckedContinuation { self.pending = $0 }
  }

  /// 진행 상태 복원 시 남아 있는 예약이 없는 상황을 재현한다.
  ///
  /// - Returns: 빈 예약 ID 집합이다.
  func pendingIdentifiers() async -> Set<String> {
    return []
  }
}

/// 안내 시작을 누르기 전까지 경로 응답을 보류하는 테스트 서비스다.
@MainActor
final class PendingPreviewService {
  /// 서버에 전달됐을 요청 수다.
  private(set) var requests = 0
  /// 검사가 지도를 확인한 뒤 응답을 허용한다.
  var canRespond = false
  /// 응답을 허용한 뒤 후보가 없는 대중교통 조회를 재현한다.
  var returnsNoRoute = false
  /// 사용자가 미리보기를 닫았을 때 조회 취소를 확인한다.
  private(set) var cancelled = false

  /// 화면 검사와 같은 실행 흐름에서 요청을 기록하고 응답 허용을 기다린다.
  ///
  /// - Throws: 조회를 취소하거나 빈 결과를 요청하면 오류를 전달한다.
  private func waitForResponse() async throws {
    self.requests += 1
    defer { self.cancelled = Task.isCancelled }
    while !self.canRespond {
      try await Task.sleep(for: .milliseconds(10))
    }
    if self.returnsNoRoute {
      throw ServiceError.noRoute
    }
  }
}

/// 첫 경로가 준비되기 전에 안내 시작 또는 뒤로가기를 재현한다.
extension PendingPreviewService: WalkingRouteService {
  /// 응답이 허용되면 고정 경로를 한 번 반환한다.
  ///
  /// - Parameters:
  ///   - origin: 테스트 출발지다.
  ///   - destination: 테스트 목적지다.
  /// - Returns: 실제 센서나 네트워크를 사용하지 않는 경로다.
  /// - Throws: 화면 전환으로 조회가 취소되거나 경로가 없으면 오류를 전달한다.
  func route(from origin: Coordinate, to destination: Coordinate) async throws -> WalkingRoute {
    try await self.waitForResponse()

    return try await DecisionRoute().route(from: origin, to: destination)
  }
}
