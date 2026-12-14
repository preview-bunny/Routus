import CoreLocation
import Foundation

// MARK: - 공통 서비스 계약

nonisolated protocol PlaceSearchService: Sendable {
  func search(_ request: PlaceSearchRequest) async throws -> PlaceSearchResponse
}

nonisolated protocol WalkingRouteService: Sendable {
  func route(from origin: Coordinate, to destination: Coordinate) async throws -> WalkingRoute
}

/// 동네나 역 이름으로 검색 기준 지역을 찾는다.
nonisolated protocol RegionSearchService: Sendable {
  func searchRegions(matching query: String) async throws -> [SearchRegion]
}

/// 장소 상세의 미니 지도 이미지를 가져온다.
nonisolated protocol StaticMapService: Sendable {
  func mapImageData(
    center: Coordinate,
    size: CGSize,
    scale: Int
  ) async throws -> Data
}

protocol LocationService: AnyObject {
  func currentCoordinate() async throws -> Coordinate
}

/// 위치 권한 상태 조회와 요청. `LocationService`와 같은 객체가 구현한다.
protocol LocationAuthorizing: AnyObject {
  var authorizationStatus: CLAuthorizationStatus { get }
  /// 권한이 아직 결정되지 않은 경우에만 시스템 팝업을 요청한다.
  func requestWhenInUseAuthorizationIfNeeded()
  /// 권한 상태가 바뀔 때 호출된다.
  var onAuthorizationChange: ((CLAuthorizationStatus) -> Void)? { get set }
}

// MARK: - 오류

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
  case server(statusCode: Int)
  /// 두 지점을 잇는 도보 경로를 찾지 못했다.
  case noRoute
  /// 출발지와 목적지가 도보 경로를 만들기에 너무 멀다.
  case routeTooFar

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

enum LocationError: Error, Equatable {
  case denied
  case restricted
  case unavailable

  var userMessage: String {
    switch self {
    case .denied: return "위치 접근 권한이 꺼져 있어요."
    case .restricted: return "이 기기에서는 위치 서비스를 사용할 수 없어요."
    case .unavailable: return "현재 위치를 확인하지 못했어요."
    }
  }
}
