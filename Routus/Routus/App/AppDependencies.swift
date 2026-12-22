import Foundation

/// 앱 전체에서 공유하는 서비스 묶음. `SceneDelegate`에서 한 번 만들어 Coordinator에 전달한다.
final class AppDependencies {
  /// 장소를 검색하는 서비스다.
  let placeSearchService: PlaceSearchService
  /// 앱의 검색 결과와 상세, 즐겨찾기 탭이 공유하는 저장소다.
  let favoritesStore: FavoritesEditingStore
  /// 도보 경로를 조회하는 서비스다.
  let walkingRouteService: WalkingRouteService
  /// 자전거 미리보기 전용 경로 조회 서비스다.
  let bicycleRouteService: WalkingRouteService
  /// 차량의 도로 경로와 요금을 조회하는 서비스다.
  let drivingRouteService: WalkingRouteService
  /// 버스와 지하철 경로 후보를 조회하는 서비스다.
  let transitRouteService: RouteOptionsService
  /// 검색 기준 지역을 찾는 서비스다.
  let regionSearchService: RegionSearchService
  /// 위치 권한과 현재 위치를 다루는 서비스다.
  let locationService: LocationService & LocationAuthorizing
  /// 최근 검색어를 보관하는 저장소다.
  let recentSearchStore: RecentSearchStore
  /// 지도 표시 객체를 만드는 함수다.
  private let mapDisplayFactory: () -> MapDisplaying

  /// 서비스 묶음을 만든다. 값이 없으면 앱 실행 환경에서 기본 서비스를 구성한다.
  ///
  /// - Parameters:
  ///   - placeSearchService: 장소 검색 서비스.
  ///   - favoritesStore: 목록과 상세가 공유할 즐겨찾기 저장소.
  ///   - walkingRouteService: 도보 경로 조회 서비스.
  ///   - bicycleRouteService: 자전거 경로 조회 서비스다.
  ///   - drivingRouteService: 자동차 경로 조회 서비스다.
  ///   - transitRouteService: 대중교통 경로 조회 서비스다.
  ///   - regionSearchService: 지역 검색 서비스.
  ///   - locationService: 위치 권한과 현재 위치 서비스. nil이면 CoreLocation 서비스를 만든다.
  ///   - recentSearchStore: 최근 검색어 저장소.
  ///   - mapDisplayFactory: 지도 표시 객체를 만드는 함수. nil이면 카카오맵 또는 안내 화면을 만든다.
  init(
    placeSearchService: PlaceSearchService? = nil,
    favoritesStore: FavoritesEditingStore? = nil,
    walkingRouteService: WalkingRouteService = URLSessionRouteService(),
    bicycleRouteService: WalkingRouteService = URLSessionRouteService(mode: .bicycle),
    drivingRouteService: WalkingRouteService = URLSessionRouteService(mode: .driving),
    transitRouteService: RouteOptionsService = URLSessionTransitRouteService(),
    regionSearchService: RegionSearchService = URLSessionRegionService(),
    locationService: (LocationService & LocationAuthorizing)? = nil,
    recentSearchStore: RecentSearchStore = RecentSearchStore(),
    mapDisplayFactory: (() -> MapDisplaying)? = nil
  ) {
    self.placeSearchService = placeSearchService ?? URLSessionPlaceSearchService()
    self.favoritesStore = favoritesStore ?? Self.makeFavoritesStore()
    self.walkingRouteService = walkingRouteService
    self.bicycleRouteService = bicycleRouteService
    self.drivingRouteService = drivingRouteService
    self.transitRouteService = transitRouteService
    self.regionSearchService = regionSearchService
    self.locationService = locationService ?? CoreLocationService()
    self.recentSearchStore = recentSearchStore
    self.mapDisplayFactory = mapDisplayFactory ?? { AppDependencies.makeDefaultMapDisplay() }
  }

  /// 앱의 즐겨찾기 저장소를 열고 초기화에 실패하면 해당 오류를 화면에 전달한다.
  ///
  /// - Returns: 읽기와 저장에 사용할 즐겨찾기 저장소.
  private static func makeFavoritesStore() -> FavoritesEditingStore {
    do {
      return try CoreDataFavoritesStore()
    } catch {
      return UnavailableFavoritesStore(error: error)
    }
  }

  /// 지도 표시 객체를 새로 만든다.
  ///
  /// - Returns: 새로 만든 지도 표시 객체.
  func makeMapDisplay() -> MapDisplaying {
    return self.mapDisplayFactory()
  }

  /// SDK 설정을 비동기로 준비하는 지도 또는 패키지 누락 안내를 만든다.
  ///
  /// - Returns: 각 화면에서 독립적으로 사용할 지도 표시 객체다.
  static func makeDefaultMapDisplay() -> MapDisplaying {
    #if canImport(KakaoMapsSDK)
    return KakaoMapDisplay()
    #else
    return UnavailableMapDisplay(
      message: "카카오맵 SDK가 연결되지 않아 지도를 표시할 수 없어요.\n"
        + "Xcode에서 KakaoMapsSDK-SPM 패키지를 추가해 주세요."
    )
    #endif
  }
}

/// 저장소 초기화 실패를 각 화면의 기존 오류 처리로 전달한다.
private struct UnavailableFavoritesStore {
  /// 저장소를 여는 과정에서 발생한 오류다.
  let error: Error
}

/// 저장소를 준비하지 못한 원인을 즐겨찾기 요청에 전달한다.
extension UnavailableFavoritesStore: FavoritesEditingStore {
  /// 즐겨찾기 목록을 조회한다.
  ///
  /// - Returns: 기기에 저장된 즐겨찾기 목록.
  /// - Throws: 저장소를 열 때 발생한 오류를 던진다.
  func loadFavorites() throws -> [FavoritePlace] {
    throw self.error
  }

  /// 장소와 추천 활동을 저장한다.
  ///
  /// - Parameters:
  ///   - place: 저장할 장소.
  ///   - recommendation: 함께 저장할 추천 활동.
  /// - Throws: 저장소를 열 때 발생한 오류를 던진다.
  func save(_ place: Place, recommendation: Recommendation?) throws {
    throw self.error
  }

  /// 지정한 장소를 저장 목록에서 삭제한다.
  ///
  /// - Parameter placeIDs: 삭제할 장소 식별자 집합.
  /// - Throws: 저장소를 열 때 발생한 오류를 던진다.
  func delete(placeIDs: Set<String>) throws {
    throw self.error
  }
}
