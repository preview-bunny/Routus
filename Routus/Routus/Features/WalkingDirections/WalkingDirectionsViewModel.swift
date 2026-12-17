import Foundation

/// 길안내 입력값을 출발 좌표와 목적지로 변환하고 이동 수단별 경로를 조회합니다.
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
  private let walkingService: WalkingRouteService
  /// 자전거 경로를 조회하는 서비스다.
  private let bicycleService: WalkingRouteService
  /// 자동차 전용 도로와 요금을 조회하는 서비스다.
  private let drivingService: WalkingRouteService
  /// 대중교통 후보를 한 번에 조회하는 서비스다.
  private let transitService: RouteOptionsService
  /// 주소와 역 이름을 검색하는 서비스입니다.
  private let regions: RegionSearchService
  /// 장소 이름을 검색하는 서비스입니다.
  private let places: PlaceSearchService

  /// 메인 지도와 공유하는 최근 검색어 저장소다.
  let history: RecentSearchStore
  /// 최초 경로 요청이 끝나기 전에 검색과 교환에 사용할 상세 진입 정보다.
  private var initialEntry: WalkingRouteEntry?
  /// 검색 또는 교환으로 확정한 지점이다. 입력란 문자열을 다시 검색하지 않는다.
  private(set) var selectedEndpoints: WalkingEndpoints?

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

  /// 현재 선택한 이동 수단의 경로만 요청한다.
  var routeService: RouteOptionsService {
    switch self.preview.mode {
    case .walking:
      return self.walkingService
    case .bicycle:
      return self.bicycleService
    case .driving:
      return self.drivingService
    case .transit:
      return self.transitService
    }
  }

  /// 지도 화면에서 사용하는 서비스와 목적지를 연결합니다.
  ///
  /// - Parameters:
  ///   - dependencies: 위치와 장소, 경로를 조회하는 서비스 모음입니다.
  ///   - destination: 상세 화면에서 선택한 목적지입니다.
  init(dependencies: AppDependencies, destination: Place?) {
    self.history = dependencies.recentSearchStore
    self.locationService = dependencies.locationService
    self.walkingService = dependencies.walkingRouteService
    self.bicycleService = dependencies.bicycleRouteService
    self.drivingService = dependencies.drivingRouteService
    self.transitService = dependencies.transitRouteService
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

  // MARK: - 길찾기 검색과 지점 교환

  /// 상세에서 확보한 두 지점은 미리보기 조회를 기다리지 않고 편집할 수 있다.
  ///
  /// - Parameter origin: 상세 화면을 떠날 때 확인한 출발지다.
  func prepareInitialEndpoints(origin: Coordinate?) {
    guard let origin, let destination = self.destination else { return }
    self.initialEntry = WalkingRouteEntry(origin: origin, destination: destination)
  }

  /// 최초 미리보기의 좌표와 이후에 직접 선택한 두 지점을 구분한다.
  var displayedEndpoints: WalkingEndpoints? {
    if let selected = self.selectedEndpoints { return selected }
    guard let entry = self.preview.entry ?? self.initialEntry else { return nil }
    /// 출발지의 자동 주소가 늦게 표시되어도 실제 좌표는 바꾸지 않는다.
    var origin = WalkingEndpoint.current(at: entry.origin)
    origin.resolvedAddress = self.locationAddress
    return WalkingEndpoints(origin: origin, destination: WalkingEndpoint(place: entry.destination))
  }

  /// 선택한 두 지점을 확정하고 기존 경로와 내 위치 보기만 초기화한다.
  ///
  /// - Parameter endpoints: 지도에 새로 표시할 두 지점이다.
  func replaceEndpoints(_ endpoints: WalkingEndpoints) {
    self.selectedEndpoints = endpoints
    self.savedRouteView = nil
    self.preview.reset()
  }

  /// 장소 정보에 없는 주소를 확인한 뒤 원래 선택한 좌표와 함께 저장한다.
  ///
  /// - Parameter field: 주소가 필요한 입력란이다.
  /// - Returns: 취소되거나 조회에 실패하면 nil, 성공하면 표시 주소다.
  func resolveAddress(for field: Field) async -> String? {
    guard let pair = self.selectedEndpoints else { return nil }
    /// 주소를 확인하는 동안 바뀔 수 있는 지점이다.
    let endpoint = field == .origin ? pair.origin : pair.destination
    guard endpoint.address == nil,
      let address = await self.addressService.streetAddress(at: endpoint.place.coordinate),
      !Task.isCancelled else { return nil }

    if field == .origin {
      self.selectedEndpoints?.origin.resolvedAddress = address
    } else {
      self.selectedEndpoints?.destination.resolvedAddress = address
    }
    return address
  }

  /// 일반 검색과 같은 장소 목록을 먼저 찾고 결과가 없으면 주소와 역을 확인한다.
  ///
  /// - Parameter query: 사용자가 제출한 장소명이나 주소다.
  /// - Returns: 상세 화면을 열지 않고 선택할 수 있는 후보들이다.
  /// - Throws: 검색 요청이 취소되거나 조회에 실패하면 오류를 전달한다.
  func searchEndpoints(_ query: String) async throws -> [Place] {
    /// 출발지 기준으로 거리 정보를 요청한다.
    let center = self.displayedEndpoints?.origin.place.coordinate ?? MapCamera.defaultCenter
    /// 일반 키워드 검색과 같은 조건을 사용한다.
    let request = PlaceSearchRequest.keyword(
      center: center,
      keyword: query,
      filters: SearchFilters()
    )
    /// 프로젝트 서버의 가상 장소도 원본 ID와 좌표를 유지한다.
    let results = try await self.places.search(request).places
    try Task.checkCancellation()
    if !results.isEmpty { return results }

    /// 일반 검색에 없는 도로명 주소와 역 후보를 확인한다.
    let regions = try await self.regions.searchRegions(matching: query)
    try Task.checkCancellation()
    if !regions.isEmpty {
      return regions.map { region in
        /// 역은 주소를 별도로 표시하고 일반 주소는 전체 이름을 사용한다.
        let station = region.id.hasPrefix("station-")
        /// 동 또는 지번 앞에 상위 주소를 붙인다.
        let address = [region.subtitle, region.name].compactMap { $0 }.joined(separator: " ")
        return Place(
          id: region.id,
          name: station ? region.name : address,
          category: station ? "지하철역" : "주소",
          coordinate: region.center,
          distanceMeters: nil,
          details: PlaceDetails(
            address: station ? region.subtitle : address,
            summary: nil,
            imageURL: nil,
            rating: nil,
            reviewCount: nil,
            openingHoursText: nil,
            priceKRWPerPerson: nil
          ),
          recommendation: nil
        )
      }
    }
    guard self.places is URLSessionPlaceSearchService else { return [] }
    return try await KakaoPlaceSearchService().search(request).places
  }

  // MARK: - 최초 경로 확인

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
    if let pair = self.selectedEndpoints { return pair.origin.isCurrentLocation }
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
    if let place = self.selectedEndpoints?.destination.place ?? cachedDestination
      ?? self.selections[.destination] ?? self.destination {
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
    if let entry = self.selectedEndpoints?.entry { return (entry.origin, entry.destination) }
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
  /// 경로를 조회한 이동 수단이다.
  let mode: RouteTransportMode
  /// 전체 이동 시간과 거리다.
  let summary: String
  /// 출발지 이름 또는 현재 위치 주소다.
  let origin: String
  /// 길찾기를 요청한 장소 이름이다.
  let destination: String
  /// 경로 시작부터 도착까지의 거리와 방향이다.
  let steps: [WalkingInstruction]
  /// 보행자용 회전을 추정하지 않고 서버에서 받은 운전 안내만 표시한다.
  let drivingGuides: [DrivingDetails.Guide]
  /// 탑승과 환승 도보를 포함하는 대중교통 구간이다.
  let transitSteps: [TransitDetails.Step]

  /// 지도에 표시한 경로로 실시간 안내와 동일한 순서의 이동 동작을 계산한다.
  ///
  /// - Parameters:
  ///   - origin: 화면에 표시한 출발지다.
  ///   - destination: 선택한 목적지 이름이다.
  ///   - route: 좌표와 구간별 안내가 포함된 경로다.
  ///   - mode: 요청한 이동 수단이다.
  init(origin: String, destination: String, route: WalkingRoute, mode: RouteTransportMode) {
    self.mode = mode
    self.origin = origin
    self.destination = destination
    /// 이동 수단과 시간, 거리를 합친 기본 문구다.
    let base = Self.summary(for: route, mode: mode)
    self.transitSteps = route.transit?.steps ?? []
    if mode == .transit {
      self.steps = []
      self.drivingGuides = []
      self.summary = base + "\n" + (route.transit?.costSummary ?? "요금 정보 없음")
        + "\n점선은 정류장과 출발·도착 지점을 잇는 직선입니다."
    } else if mode == .driving {
      self.steps = []
      self.drivingGuides = route.driving?.guides ?? []
      /// 서버가 제공한 요금만 원 단위로 표시한다.
      var fares: [String] = []
      if let toll = route.driving?.toll, toll >= 0 {
        fares.append("통행료 \(toll.formatted())원")
      }
      if let taxi = route.driving?.taxi, taxi > 0 {
        fares.append("예상 택시비 \(taxi.formatted())원")
      }
      self.summary = fares.isEmpty ? base : base + "\n" + fares.joined(separator: " · ")
    } else {
      /// 경로 좌표와 제공자의 안내 문구를 함께 분석한 결과다.
      var instructions = WalkingInstructions(route: route)
      self.steps = instructions.remaining(fraction: 1)
      self.drivingGuides = []
      self.summary = base
    }
  }

  /// 미리보기와 상세 시트에서 같은 시간과 거리를 표시한다.
  ///
  /// - Parameters:
  ///   - route: 거리와 예상 시간을 받은 경로다.
  ///   - mode: 경로를 조회한 이동 수단이다.
  /// - Returns: 이동 수단과 예상 시간, 총거리 문구다.
  static func summary(for route: WalkingRoute, mode: RouteTransportMode) -> String {
    /// 요약에 표시할 이동 수단이다.
    let transport = mode.title
    /// 예상 시간이 없는 경우 임의의 시간을 표시하지 않는다.
    let seconds = route.expectedTravelTimeSeconds
    /// 이동 수단과 제공된 예상 시간을 함께 표기한다.
    let time = seconds > 0
      ? PlaceFormatters.durationText(seconds: seconds, transport: transport)
      : "\(transport) 시간 정보 없음"
    /// 이동 경로를 따라 측정한 총거리다.
    let meters = route.distanceMeters > 0
      ? route.distanceMeters : Int(WalkingInstructions(route: route).total.rounded())
    /// 표시 단위로 변환한 경로 거리다.
    let distance = PlaceFormatters.distanceText(meters: meters)
    return "\(time)  ·  \(distance)"
  }
}
