import CoreLocation
import Foundation

// MARK: - 공통 서비스 계약

/// 길찾기 화면에서 선택할 이동 수단과 표시 순서다.
nonisolated enum RouteTransportMode: Int {
  /// 실시간 안내를 지원하는 기본 이동 수단이다.
  case walking
  /// 자전거 도로를 이용하는 경로 미리보기다.
  case bicycle
  /// 차량이 통행할 수 있는 도로를 따라가는 자동차 경로다.
  case driving
  /// 버스와 지하철, 도보 환승을 포함하는 대중교통 경로다.
  case transit

  /// 경로 요약과 오류 메시지에 표시할 이동 수단 이름이다.
  var title: String {
    switch self {
    case .walking: return "도보"
    case .bicycle: return "자전거"
    case .driving: return "자동차"
    case .transit: return "대중교통"
    }
  }
}

/// 한 번의 요청으로 비교 가능한 경로 목록을 가져온다.
nonisolated protocol RouteOptionsService: Sendable {
  /// 두 지점 사이의 경로 후보를 조회한다.
  ///
  /// - Parameters:
  ///   - origin: 출발 좌표다.
  ///   - destination: 도착 좌표다.
  /// - Returns: 제공자가 추천한 순서의 경로 목록이다.
  /// - Throws: 경로를 구할 수 없거나 요청이 실패한 경우 오류를 전달한다.
  func routes(from origin: Coordinate, to destination: Coordinate) async throws -> [WalkingRoute]
}

/// 한 개의 경로를 반환하는 이동 수단의 조회 계약이다.
nonisolated protocol WalkingRouteService: RouteOptionsService {
  /// 두 지점 사이의 경로를 조회한다.
  ///
  /// - Parameters:
  ///   - origin: 출발지 좌표.
  ///   - destination: 도착지 좌표.
  /// - Returns: 조회한 이동 경로.
  /// - Throws: 요청이 실패하거나 경로가 없으면 `ServiceError`.
  func route(from origin: Coordinate, to destination: Coordinate) async throws -> WalkingRoute
}

/// 단일 경로 서비스도 같은 미리보기에서 사용할 수 있게 한다.
extension WalkingRouteService {
  /// 조회한 경로를 한 개의 후보로 반환한다.
  ///
  /// - Parameters:
  ///   - origin: 출발 좌표다.
  ///   - destination: 도착 좌표다.
  /// - Returns: 조회한 경로 하나를 담은 배열이다.
  /// - Throws: 기존 서비스에서 발생한 오류를 전달한다.
  nonisolated func routes(
    from origin: Coordinate,
    to destination: Coordinate
  ) async throws -> [WalkingRoute] {
    [try await self.route(from: origin, to: destination)]
  }
}

/// 동네나 역 이름으로 검색 기준 지역을 찾는다.
nonisolated protocol RegionSearchService: Sendable {
  /// 동네나 역 이름으로 검색 기준 지역 후보를 찾는다.
  ///
  /// - Parameter query: 검색어.
  /// - Returns: 지역 후보 목록.
  /// - Throws: 요청이 실패하면 `ServiceError`.
  func searchRegions(matching query: String) async throws -> [SearchRegion]
}

/// 현재 위치 좌표를 확인하는 서비스 계약이다.
protocol LocationService: AnyObject {
  /// 현재 위치 좌표를 확인한다.
  ///
  /// - Returns: 현재 위치 좌표.
  /// - Throws: 권한이 없거나 위치를 확인하지 못하면 `LocationError`.
  func currentCoordinate() async throws -> Coordinate
}

/// 즐겨찾기에 저장된 장소와 추천 활동을 관리하는 공통 계약이다.
@MainActor
protocol FavoritesStore {
  /// 저장한 장소와 추천 활동을 불러온다.
  ///
  /// - Returns: 저장한 즐겨찾기 목록이다.
  /// - Throws: 기존 즐겨찾기를 읽지 못한 경우 오류를 던진다.
  func loadFavorites() throws -> [FavoritePlace]

  /// 장소와 추천 활동을 즐겨찾기에 저장한다.
  ///
  /// - Parameters:
  ///   - place: 즐겨찾기에 저장할 장소다.
  ///   - recommendation: 함께 저장할 추천 활동이다. 추천 활동이 없으면 nil이다.
  /// - Throws: 장소를 저장하지 못한 경우 오류를 던진다.
  func save(_ place: Place, recommendation: Recommendation?) throws
}

/// 위치 권한 상태 조회와 요청. `LocationService`와 같은 객체가 구현한다.
protocol LocationAuthorizing: AnyObject {
  /// 현재 위치 권한 상태다.
  var authorizationStatus: CLAuthorizationStatus { get }
  /// 권한이 아직 결정되지 않은 경우에만 시스템 팝업을 요청한다.
  func requestWhenInUseAuthorizationIfNeeded()
  /// 권한 상태가 바뀔 때 호출된다.
  var onAuthorizationChange: ((CLAuthorizationStatus) -> Void)? { get set }
}

// MARK: - 오류

/// 카카오 API 호출과 경로 조회에서 발생하는 오류다.
nonisolated enum ServiceError: Error, Equatable {
  /// 통신 자체가 실패했다.
  case network
  /// 응답을 해석하지 못했다.
  case decoding
  /// API 키가 없거나 거부됐다.
  case unauthorized
  /// 앱에서 카카오맵 서비스를 사용하도록 설정하지 않았다.
  case serviceDisabled
  /// 호출 한도를 넘었다.
  case rateLimited
  /// 서버가 정상 응답이 아닌 상태 코드를 돌려준 경우다.
  case server(statusCode: Int)
  /// 두 지점을 잇는 도보 경로를 찾지 못했다.
  case noRoute
  /// 출발지와 목적지가 도보 경로를 만들기에 너무 멀다.
  case routeTooFar

  /// 사용자에게 보여줄 오류 안내 문구다.
  var userMessage: String {
    switch self {
    case .network:
      return "네트워크에 연결할 수 없어요. 연결을 확인하고 다시 시도해 주세요."
    case .decoding:
      return "검색 결과를 해석하지 못했어요."
    case .unauthorized:
      return "카카오 API 인증에 실패했어요. API 키를 확인해 주세요."
    case .serviceDisabled:
      return "카카오맵 서비스가 비활성화돼 있어요. 카카오 개발자 콘솔 설정을 확인해 주세요."
    case .rateLimited:
      return "요청이 많아 잠시 후 다시 시도해 주세요."
    case .server:
      return "서버 오류로 결과를 불러오지 못했어요."
    case .noRoute:
      return "도보 경로를 찾지 못했어요."
    case .routeTooFar:
      return "거리가 너무 멀어 도보 경로를 만들 수 없어요."
    }
  }
}

/// 현재 위치 확인에서 발생하는 오류다.
enum LocationError: Error, Equatable {
  /// 사용자가 위치 접근 권한을 거부한 경우다.
  case denied
  /// 기기 제한으로 위치 서비스를 쓸 수 없는 경우다.
  case restricted
  /// 권한은 있지만 현재 위치를 확인하지 못한 경우다.
  case unavailable

  /// 사용자에게 보여줄 오류 안내 문구다.
  var userMessage: String {
    switch self {
    case .denied: return "위치 접근 권한이 꺼져 있어요."
    case .restricted: return "이 기기에서는 위치 서비스를 사용할 수 없어요."
    case .unavailable: return "현재 위치를 확인하지 못했어요."
    }
  }
}
