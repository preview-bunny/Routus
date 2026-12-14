import Foundation

/// 앱 전체에서 공유하는 서비스 묶음. `SceneDelegate`에서 한 번 만들어 Coordinator에 전달한다.
final class AppDependencies {
  let placeSearchService: PlaceSearchService
  let walkingRouteService: WalkingRouteService
  let regionSearchService: RegionSearchService
  let staticMapService: StaticMapService
  let locationService: LocationService & LocationAuthorizing
  let recentSearchStore: RecentSearchStore
  private let mapDisplayFactory: () -> MapDisplaying

  init(
    placeSearchService: PlaceSearchService = KakaoPlaceSearchService(),
    walkingRouteService: WalkingRouteService = KakaoWalkingRouteService(),
    regionSearchService: RegionSearchService = KakaoRegionSearchService(),
    staticMapService: StaticMapService = KakaoStaticMapService(),
    locationService: (LocationService & LocationAuthorizing)? = nil,
    recentSearchStore: RecentSearchStore = RecentSearchStore(),
    mapDisplayFactory: (() -> MapDisplaying)? = nil
  ) {
    self.placeSearchService = placeSearchService
    self.walkingRouteService = walkingRouteService
    self.regionSearchService = regionSearchService
    self.staticMapService = staticMapService
    self.locationService = locationService ?? CoreLocationService()
    self.recentSearchStore = recentSearchStore
    self.mapDisplayFactory = mapDisplayFactory ?? { AppDependencies.makeDefaultMapDisplay() }
  }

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
