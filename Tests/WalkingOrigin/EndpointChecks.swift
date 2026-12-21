import Foundation

/// 주소 표시와 경로 조회가 같은 장소의 정보를 사용하는지 검증한다.
///
/// - Throws: 선택한 두 좌표로 미리보기를 준비하지 못하면 오류를 전달한다.
func checkEndpointSelection() async throws {
  /// 동일한 장소 이름에 서로 다른 좌표와 주소를 구성한다.
  ///
  /// - Parameters:
  ///   - id: 검색 결과의 고유 식별자다.
  ///   - point: 경로 요청에 전달할 좌표다.
  ///   - address: 서버에서 제공한 주소다.
  /// - Returns: 미리보기에 사용할 장소다.
  func endpoint(_ id: String, _ point: Coordinate, _ address: String?) -> WalkingEndpoint {
    /// 사진과 가격이 없어도 경로를 조회할 수 있는 장소다.
    let place = Place(
      id: id,
      name: "온기 카페",
      category: "카페",
      coordinate: point,
      distanceMeters: nil,
      details: PlaceDetails(
        address: address,
        summary: nil,
        imageURL: nil,
        rating: nil,
        reviewCount: nil,
        openingHoursText: nil,
        priceKRWPerPerson: nil
      ),
      recommendation: nil
    )

    return WalkingEndpoint(place: place)
  }

  /// 반대쪽 입력란을 바꾸어도 유지할 출발 좌표다.
  let origin = Coordinate(latitude: 37.5445, longitude: 127.056)
  /// 주소가 같은 다른 건물의 좌표다.
  let other = Coordinate(latitude: 37.545, longitude: 127.057)
  /// 목록에서 최종 선택한 장소의 좌표다.
  let selected = Coordinate(latitude: 37.546, longitude: 127.058)

  /// 같은 주소를 공유하는 원래 장소다.
  var pair = WalkingEndpoints(
    origin: .current(at: origin),
    destination: endpoint("A", other, "서울 성동구 테스트로 1")
  )

  /// 경로 조회에서 이전 목적지가 남는지 확인한다.
  let preview = WalkingRoutePreview()
  _ = try await preview.resolveEntry { pair.entry }
  pair.destination = endpoint("B", selected, " 서울 성동구 테스트로 1 ")
  preview.reset()
  /// 새로 선택한 장소가 전달된 미리보기다.
  let entry = try await preview.resolveEntry { pair.entry }
  precondition(pair.destination.title == "서울 성동구 테스트로 1")
  precondition(entry.origin == origin && entry.destination.id == "B")
  precondition(entry.destination.coordinate == selected)
  print("✅ 동일 이름과 주소의 장소 선택 시 출발지 유지 및 도착 좌표 갱신")

  pair.swap()
  precondition(pair.entry.origin == selected && pair.entry.destination.coordinate == origin)
  precondition(pair.destination.isCurrentLocation && !pair.origin.isCurrentLocation)
  pair.swap()
  precondition(pair.origin.isCurrentLocation && pair.entry.destination == entry.destination)
  print("✅ 두 지점 교환과 원상 복구")

  pair.destination = endpoint("C", selected, "  ")
  precondition(pair.destination.title == "온기 카페")
  pair.destination.resolvedAddress = "서울 성동구 테스트로 2"
  precondition(pair.destination.title == "서울 성동구 테스트로 2")
  precondition(pair.entry.destination.coordinate == selected)
  print("✅ 주소 누락 시 장소명 표시 후 좌표 조회 주소만 갱신")

  pair.origin = endpoint("D", other, "서울 성동구 테스트로 3")
  precondition(pair.entry.origin == other && pair.entry.destination.id == "C")
  precondition(pair.destination.title == "서울 성동구 테스트로 2")
  pair.swap()
  precondition(pair.origin.title == "서울 성동구 테스트로 2")
  precondition(pair.destination.title == "서울 성동구 테스트로 3")
  precondition(pair.entry.origin == selected && pair.entry.destination.id == "D")
  precondition(pair.entry.destination.coordinate == other)
  precondition(!pair.origin.isCurrentLocation && !pair.destination.isCurrentLocation)
  print("✅ 직접 선택한 출발지와 도착지의 주소·좌표·장소 ID 교환")
}
