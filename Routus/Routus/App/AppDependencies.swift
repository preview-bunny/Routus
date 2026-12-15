import Foundation

/// 앱 전체에서 공유하는 서비스 묶음. `SceneDelegate`에서 한 번 만들어 Coordinator에 전달한다.
final class AppDependencies {
  /// 장소를 검색하는 서비스.
  let placeSearchService: PlaceSearchService
  /// 도보 경로를 조회하는 서비스.
  let walkingRouteService: WalkingRouteService
  /// 검색 기준 지역을 찾는 서비스.
  let regionSearchService: RegionSearchService
  /// 위치 권한과 현재 위치를 다루는 서비스.
  let locationService: LocationService & LocationAuthorizing
  /// 최근 검색어를 보관하는 저장소.
  let recentSearchStore: RecentSearchStore
  /// 즐겨찾기 목록, 검색 결과, 장소 상세가 공유하는 영속 저장소입니다.
  private(set) lazy var favoritesStore = Result { try CoreDataFavoritesStore() }
  /// 지도 표시 객체를 만드는 함수.
  private let mapDisplayFactory: () -> MapDisplaying

  /// 서비스 묶음을 만든다. 값을 넘기지 않으면 카카오 서비스와 CoreLocation 서비스를 쓴다.
  ///
  /// - Parameters:
  ///   - placeSearchService: 장소 검색 서비스.
  ///   - walkingRouteService: 도보 경로 조회 서비스.
  ///   - regionSearchService: 지역 검색 서비스.
  ///   - locationService: 위치 권한과 현재 위치 서비스. nil이면 CoreLocation 서비스를 만든다.
  ///   - recentSearchStore: 최근 검색어 저장소.
  ///   - mapDisplayFactory: 지도 표시 객체를 만드는 함수. nil이면 카카오맵 또는 안내 화면을 만든다.
  init(
    placeSearchService: PlaceSearchService = KakaoPlaceSearchService(),
    walkingRouteService: WalkingRouteService = KakaoWalkingRouteService(),
    regionSearchService: RegionSearchService = KakaoRegionSearchService(),
    locationService: (LocationService & LocationAuthorizing)? = nil,
    recentSearchStore: RecentSearchStore = RecentSearchStore(),
    mapDisplayFactory: (() -> MapDisplaying)? = nil
  ) {
    self.placeSearchService = placeSearchService
    self.walkingRouteService = walkingRouteService
    self.regionSearchService = regionSearchService
    self.locationService = locationService ?? CoreLocationService()
    self.recentSearchStore = recentSearchStore
    self.mapDisplayFactory = mapDisplayFactory ?? { AppDependencies.makeDefaultMapDisplay() }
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
