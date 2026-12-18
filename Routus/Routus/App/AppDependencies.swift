import Foundation

/// 앱 전체에서 공유하는 서비스 묶음. `SceneDelegate`에서 한 번 만들어 Coordinator에 전달한다.
final class AppDependencies {
  /// 장소를 검색하는 서비스.
  let placeSearchService: PlaceSearchService
  /// 앱의 검색 결과와 상세, 즐겨찾기 탭이 공유하는 저장소다.
  let favoritesStore: FavoritesEditingStore
  /// 도보 경로를 조회하는 서비스.
  let walkingRouteService: WalkingRouteService
  /// 자전거 미리보기 전용 경로 조회 서비스다.
  let bicycleRouteService: WalkingRouteService
  /// 차량의 도로 경로와 요금을 조회하는 서비스다.
  let drivingRouteService: WalkingRouteService
  /// 버스와 지하철 경로 후보를 조회하는 서비스다.
  let transitRouteService: RouteOptionsService
  /// 검색 기준 지역을 찾는 서비스.
  let regionSearchService: RegionSearchService
  /// 위치 권한과 현재 위치를 다루는 서비스.
  let locationService: LocationService & LocationAuthorizing
  /// 최근 검색어를 보관하는 저장소.
  let recentSearchStore: RecentSearchStore
  /// 지도 표시 객체를 만드는 함수.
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
    walkingRouteService: WalkingRouteService = KakaoWalkingRouteService(),
    bicycleRouteService: WalkingRouteService = KakaoWalkingRouteService(mode: .bicycle),
    drivingRouteService: WalkingRouteService = KakaoDrivingRouteService(),
    transitRouteService: RouteOptionsService = KakaoTransitRouteService(),
    regionSearchService: RegionSearchService = KakaoRegionSearchService(),
    locationService: (LocationService & LocationAuthorizing)? = nil,
    recentSearchStore: RecentSearchStore = RecentSearchStore(),
    mapDisplayFactory: (() -> MapDisplaying)? = nil
  ) {
    self.placeSearchService = placeSearchService ?? Self.makePlaceSearchService()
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

  /// 검색 서버 주소가 설정된 실행 환경에서는 세 가지 검색을 같은 서버로 보낸다.
  ///
  /// - Returns: 앱 실행 환경에서 사용할 장소 검색 서비스.
  private static func makePlaceSearchService() -> PlaceSearchService {
    /// 환경 변수나 앱 설정에서 읽은 전체 장소 검색 주소다.
    let configuredAddress = ProcessInfo.processInfo.environment["ROUTUS_PLACE_SEARCH_ENDPOINT"]
      ?? Bundle.main.object(forInfoDictionaryKey: "RoutusPlaceSearchEndpoint") as? String
    if let configuredAddress,
       let endpoint = URL(string: configuredAddress),
       endpoint.scheme?.lowercased() == "https", endpoint.host != nil {
      return URLSessionPlaceSearchService(endpoint: endpoint)
    }
    return LocalPlaceSearchService()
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
  /// - Returns: 새로 만든 지도 표시 객체.
  func makeMapDisplay() -> MapDisplaying {
    return self.mapDisplayFactory()
  }

  /// 카카오맵 SDK와 네이티브 앱 키가 모두 준비된 경우에만 실제 지도를 만든다.
  static func makeDefaultMapDisplay() -> MapDisplaying {
    #if canImport(KakaoMapsSDK)
    guard !KakaoAPIKey.nativeAppKey.isEmpty else {
      return UnavailableMapDisplay(
        message: "카카오 네이티브 앱 키가 없어 지도를 표시할 수 없어요.\n"
          + "KakaoAPIKey.swift의 nativeAppKey를 설정해 주세요."
      )
    }
    return KakaoMapDisplay(appKey: KakaoAPIKey.nativeAppKey)
    #else
    return UnavailableMapDisplay(
      message: "카카오맵 SDK가 연결되지 않아 지도를 표시할 수 없어요.\n"
        + "Xcode에서 KakaoMapsSDK-SPM 패키지를 추가해 주세요."
    )
    #endif
  }
}

/// 서버를 설정하기 전에 키워드와 주변 장소를 조회할 수 있게 한다.
private struct LocalPlaceSearchService: PlaceSearchService {
  /// 키워드와 현재 위치로 장소를 조회하는 서비스다.
  private let kakao = KakaoPlaceSearchService()

  /// 검색 모드에 맞춰 카카오 검색을 실행하거나 추천 서버 설정 오류를 전달한다.
  ///
  /// - Parameter request: 검색 모드와 기준 위치, 검색 조건을 담은 요청.
  /// - Returns: 요청으로 조회한 장소 목록.
  /// - Throws: 카카오 검색에 실패하거나 추천 서버 주소가 빠져 있는 경우 발생한다.
  func search(_ request: PlaceSearchRequest) async throws -> PlaceSearchResponse {
    if request.mode == .conditions {
      throw PlaceSearchError.endpointUnavailable
    }
    return try await self.kakao.search(request)
  }
}

/// 저장소 초기화 실패를 각 화면의 기존 오류 처리로 전달한다.
private struct UnavailableFavoritesStore: FavoritesEditingStore {
  /// 저장소를 여는 과정에서 발생한 오류다.
  let error: Error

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
