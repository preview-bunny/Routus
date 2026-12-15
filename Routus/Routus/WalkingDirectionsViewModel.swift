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

  // TODO: 실제 위치 연동을 복원할 때 초기값을 nil로 변경하고 강남역 좌표를 제거합니다.
  /// 첫 진입 시에만 사용하는 테스트 출발지입니다.
  ///
  /// nil이면 기기 위치로 시작하며 출발지를 수정하면 임시 설정을 해제합니다.
  private(set) var temporaryOrigin: (name: String, coordinate: Coordinate)? = (
    name: "강남역",
    coordinate: Coordinate(latitude: 37.497930, longitude: 127.027580)
  )

  /// 기기 좌표의 주소를 조회하는 서비스입니다.
  private let addressService = KakaoLocationAddressService()
  /// 사용자가 직접 입력한 주소와 구별할 기기 위치의 표시 주소입니다.
  private var locationAddress: String?

  /// 출발 위치를 확인하는 서비스입니다.
  let locationService: LocationService
  /// 도보 경로를 조회하는 서비스입니다.
  let routeService: WalkingRouteService
  /// 주소와 역 이름을 검색하는 서비스입니다.
  private let regions: RegionSearchService
  /// 장소 이름을 검색하는 서비스입니다.
  private let places: PlaceSearchService

  /// 상세 화면에서 선택한 장소입니다.
  let destination: Place?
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

  /// 후보에서 선택한 장소를 해당 입력란에 연결합니다.
  ///
  /// - Parameters:
  ///   - place: 사용자가 고른 검색 결과이며 입력을 수정하면 nil로 초기화합니다.
  ///   - field: 출발지 또는 도착지 입력란 이름입니다.
  func select(_ place: Place?, for field: Field) {
    if field == .origin {
      self.temporaryOrigin = nil
      self.locationAddress = nil
    }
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

  /// 현재 위치를 요청한 경우에만 위치 권한을 확인합니다.
  ///
  /// - Parameters:
  ///   - from: 공백을 정리한 출발지 입력값입니다.
  ///   - to: 공백을 정리한 도착지 입력값입니다.
  /// - Returns: 경로 조회에 사용할 출발 좌표와 목적지입니다.
  /// - Throws: 위치 확인이나 검색에 실패하거나 후보 선택이 필요한 경우 오류를 던집니다.
  func endpoints(
    from: String,
    to: String
  ) async throws -> (origin: Coordinate, destination: Place) {
    guard !from.isEmpty else { throw InputError.notFound(.origin) }
    guard !to.isEmpty else { throw InputError.notFound(.destination) }

    /// 임시 출발지, 기기 위치 또는 직접 입력한 장소의 좌표입니다.
    let origin: Coordinate
    /// 장소명 재검색 없이 사용할 초기 출발지입니다.
    if let initial = self.temporaryOrigin, initial.name == from {
      origin = initial.coordinate
    } else if self.usesCurrentLocation(from) {
      origin = try await self.locationService.currentCoordinate()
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
