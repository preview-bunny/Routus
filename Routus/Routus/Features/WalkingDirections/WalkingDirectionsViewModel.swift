import Foundation

/// 길안내 입력값을 출발 좌표와 목적지로 변환하고 도보 경로를 조회합니다.
final class WalkingDirectionsViewModel {
  /// 사용자가 경로를 지정하는 두 입력란입니다.
  enum Field: String {
    /// 출발 위치를 지정합니다.
    case origin = "출발지"
    /// 도착 위치를 지정합니다.
    case destination = "도착지"
  }

  /// 직접 입력한 지점을 한 곳으로 결정하지 못한 이유입니다.
  enum InputError: Error {
    /// 검색 결과가 없는 입력란의 이름입니다.
    case notFound(Field)
    /// 같은 검색어에 해당하는 후보 중 한 곳을 선택해야 합니다.
    case choose(Field, [Place])
  }

  /// 기기 위치를 출발지로 사용할 때 표시하는 문구입니다.
  static let currentLocation = "현재 위치"

  /// 기기 좌표의 주소를 조회하는 서비스입니다.
  private let addressService = KakaoLocationAddressService()
  /// 사용자가 직접 입력한 주소와 구별할 기기 위치의 표시 주소입니다.
  private var locationAddress: String?

  /// 출발 위치를 확인하는 서비스입니다.
  let locationService: LocationService
  /// 경로 재시도와 안내 시작에서 공유할 미리보기 상태다.
  let preview = WalkingRoutePreview()
  /// 도보 경로를 조회하는 서비스입니다.
  let routeService: WalkingRouteService
  /// 주소와 역 이름을 검색하는 서비스입니다.
  private let regions: RegionSearchService
  /// 장소 이름을 검색하는 서비스입니다.
  private let places: PlaceSearchService

  /// 상세 화면에서 선택한 장소입니다.
  let destination: Place?
  /// 내 위치를 보는 동안 보관하는 이전 지도 범위다.
  private(set) var savedRouteView: MapCamera?
  /// 직접 선택한 검색 결과를 입력란별로 보관합니다.
  private var selections: [Field: Place] = [:]

  /// 상세에서 받은 주소가 없으면 장소 이름으로 도착란을 채웁니다.
  var destinationText: String {
    /// 앞뒤 공백을 제거한 장소 주소입니다.
    let address = self.destination?.details?.address?
      .trimmingCharacters(in: .whitespacesAndNewlines)
    return address.flatMap { $0.isEmpty ? nil : $0 } ?? self.destination?.name ?? ""
  }

  /// 지도 화면에서 사용하는 서비스와 목적지를 연결합니다.
  ///
  /// - Parameters:
  ///   - dependencies: 위치와 장소, 경로를 조회하는 서비스 모음입니다.
  ///   - destination: 상세 화면에서 선택한 목적지입니다.
  init(dependencies: AppDependencies, destination: Place?) {
    self.locationService = dependencies.locationService
    self.routeService = dependencies.walkingRouteService
    self.regions = dependencies.regionSearchService
    self.places = dependencies.placeSearchService
    self.destination = destination
  }

  /// 기존 경로 화면을 보관하고 현재 위치에 맞춘 카메라를 만든다.
  ///
  /// - Parameters:
  ///   - coordinate: 확인한 기기 위치다.
  ///   - camera: 전환 전 지도 중심, 확대 단계와 회전각이다.
  /// - Returns: 기존 확대 단계와 방향을 유지한 내 위치 카메라다.
  func focusOnLocation(
    _ coordinate: Coordinate,
    camera: MapCamera
  ) -> MapCamera {
    self.savedRouteView = camera
    return MapCamera(center: coordinate, zoomLevel: camera.zoomLevel, rotation: camera.rotation)
  }

  /// 내 위치 보기를 끝내고 이전 경로 화면 정보를 한 번만 반환한다.
  ///
  /// - Returns: 복원할 지도 범위다. 내 위치 보기가 아니면 nil이다.
  func restoreRouteView() -> MapCamera? {
    defer { self.savedRouteView = nil }
    return self.savedRouteView
  }

  /// 후보에서 선택한 장소를 해당 입력란에 연결합니다.
  ///
  /// - Parameters:
  ///   - place: 사용자가 고른 검색 결과이며 입력을 수정하면 nil로 초기화합니다.
  ///   - field: 출발지 또는 도착지 입력란 이름입니다.
  func select(_ place: Place?, for field: Field) {
    if field == .origin {
      self.locationAddress = nil
    }
    self.preview.reset()
    self.selections[field] = place
  }

  /// 현재 위치를 표시할 주소를 조회하고 직접 입력으로 전환하면 결과를 무시합니다.
  ///
  /// - Parameter coordinate: 기기에서 확인한 위도와 경도이며 단위는 도입니다.
  /// - Returns: 현재 위치의 주소이며 조회에 실패하거나 취소되면 nil입니다.
  func loadLocationAddress(at coordinate: Coordinate) async -> String? {
    /// 기기 위치의 동 단위 주소입니다.
    let address = try? await self.addressService.address(at: coordinate)
    guard !Task.isCancelled else { return nil }
    self.locationAddress = address
    return address
  }

  /// 출발지 문구가 기기에서 자동으로 채운 위치인지 확인합니다.
  ///
  /// - Parameter text: 출발지 입력란에 표시된 문구입니다.
  /// - Returns: 동 중심 대신 기기의 실제 좌표를 사용해야 하면 참입니다.
  func usesCurrentLocation(_ text: String) -> Bool {
    return text == Self.currentLocation || text == self.locationAddress
  }

  /// 기존 경로나 상세의 좌표가 없을 때만 상세 주소를 검색해 안내 목적지를 정한다.
  ///
  /// - Parameters:
  ///   - cachedDestination: 경로 조회에서 확인한 도착 장소다.
  ///   - address: 상세 화면에서 전달한 주소다.
  /// - Returns: 현재 위치와 도착 장소다.
  /// - Throws: 위치를 얻지 못하거나 주소 검색이 실패하면 오류를 던진다.
  func guidanceEndpoints(
    cachedDestination: Place?,
    address: String
  ) async throws -> (origin: Coordinate, destination: Place) {
    if let place = cachedDestination ?? self.destination {
      return (try await self.locationService.currentCoordinate(), place)
    }
    return try await self.endpoints(from: Self.currentLocation, to: address)
  }

  /// 현재 위치를 요청한 경우에만 위치 권한을 확인합니다.
  ///
  /// - Parameters:
  ///   - from: 공백을 정리한 출발지 입력값입니다.
  ///   - to: 공백을 정리한 도착지 입력값입니다.
  ///   - current: 상세에서 확인한 첫 출발 좌표이며 직접 지정한 출발지에는 적용하지 않는다.
  /// - Returns: 경로 조회에 사용할 출발 좌표와 목적지입니다.
  /// - Throws: 위치 확인이나 검색에 실패하거나 후보 선택이 필요한 경우 오류를 던집니다.
  func endpoints(
    from: String,
    to: String,
    current: Coordinate? = nil
  ) async throws -> (origin: Coordinate, destination: Place) {
    guard !from.isEmpty else { throw InputError.notFound(.origin) }
    guard !to.isEmpty else { throw InputError.notFound(.destination) }

    /// 기기 위치 또는 직접 입력한 장소의 좌표입니다.
    let origin: Coordinate
    if self.usesCurrentLocation(from) {
      if let current {
        origin = current
      } else {
        origin = try await self.locationService.currentCoordinate()
      }
    } else {
      origin = try await self.resolve(
        from,
        field: .origin,
        center: self.destination?.coordinate ?? MapCamera.defaultCenter
      ).coordinate
    }
    try Task.checkCancellation()
    /// 주소를 변경하지 않은 경우 그대로 사용할 원래 목적지입니다.
    if let destination = self.destination, self.selections[.destination] == nil,
      to == self.destinationText {
      return (origin, destination)
    }
    return (origin, try await self.resolve(to, field: .destination, center: origin))
  }

  /// 주소와 역을 먼저 검색하고 결과가 없으면 주변 장소 이름으로 검색합니다.
  ///
  /// - Parameters:
  ///   - text: 공백을 정리한 주소 또는 장소명입니다.
  ///   - field: 결과를 표시할 입력란 이름입니다.
  ///   - center: 장소 이름을 검색할 기준 좌표입니다.
  /// - Returns: 입력과 일치하는 단일 장소입니다.
  /// - Throws: 조회 실패, 결과 없음 또는 후보 선택이 필요한 경우 오류를 던집니다.
  private func resolve(_ text: String, field: Field, center: Coordinate) async throws -> Place {
    /// 같은 입력란에서 직접 선택한 장소입니다.
    if let selection = self.selections[field], selection.name == text {
      return selection
    }

    /// 주소나 역 이름으로 조회한 위치 후보입니다.
    let matches = try await self.regions.searchRegions(matching: text)
    try Task.checkCancellation()
    /// 지도 표시와 길찾기에 사용할 장소 후보입니다.
    var candidates = matches.map { region in
      Place(
        id: region.id,
        name: [region.subtitle, region.name].compactMap { $0 }.joined(separator: " "),
        category: "주소",
        coordinate: region.center,
        distanceMeters: nil,
        details: nil,
        recommendation: nil
      )
    }
    if candidates.isEmpty {
      candidates = try await self.places.search(
        .keyword(center: center, keyword: text, filters: SearchFilters())
      ).places
    }

    /// 결과가 하나면 바로 사용할 장소입니다.
    guard let first = candidates.first else { throw InputError.notFound(field) }
    guard candidates.count == 1 else { throw InputError.choose(field, candidates) }
    return first
  }
}

/// 경로 상세 시트에 표시할 전체 요약과 출발부터 도착까지의 안내다.
struct WalkingRouteDetails {
  /// 전체 도보 시간과 거리다.
  let summary: String
  /// 출발지 이름 또는 현재 위치 주소다.
  let origin: String
  /// 길찾기를 요청한 장소 이름이다.
  let destination: String
  /// 경로 시작부터 도착까지의 거리와 방향이다.
  let steps: [WalkingInstruction]

  /// 지도에 표시한 경로로 실시간 안내와 동일한 순서의 이동 동작을 계산한다.
  ///
  /// - Parameters:
  ///   - origin: 화면에 표시한 출발지다.
  ///   - destination: 선택한 목적지 이름이다.
  ///   - route: 좌표와 구간별 안내가 포함된 도보 경로다.
  init(origin: String, destination: String, route: WalkingRoute) {
    self.origin = origin
    self.destination = destination
    /// 경로 좌표와 제공자의 안내 문구를 함께 분석한 결과다.
    var instructions = WalkingInstructions(route: route)
    self.steps = instructions.remaining(fraction: 1)
    /// 예상 시간이 없는 경우 임의의 시간을 표시하지 않는다.
    let time = route.expectedTravelTimeSeconds > 0
      ? PlaceFormatters.walkingDurationText(seconds: route.expectedTravelTimeSeconds)
      : "도보 시간 정보 없음"
    /// 도보 경로를 따라 측정한 총거리다.
    let distance = PlaceFormatters.distanceText(meters: Int(instructions.total.rounded()))
    self.summary = "\(time)  ·  \(distance)"
  }
}
