import Foundation

/// 길찾기 입력란에 표시할 주소와 지도에서 사용할 원본 장소를 함께 유지한다.
struct WalkingEndpoint {
  /// 이름이나 주소가 같아도 선택한 장소의 ID와 좌표를 유지한다.
  let place: Place
  /// 출발지로 사용할 때 기기 위치를 다시 확인하는 항목이다.
  var isCurrentLocation = false
  /// 장소 정보에 주소가 없을 때 좌표로 확인한 주소다.
  var resolvedAddress: String?

  /// 서버에서 제공한 주소가 비어 있으면 좌표 조회 결과를 사용한다.
  var address: String? {
    /// 앞뒤 공백을 제거한 주소다.
    let text = self.place.details?.address?.trimmingCharacters(in: .whitespacesAndNewlines)
    return text.flatMap { $0.isEmpty ? nil : $0 } ?? self.resolvedAddress
  }

  /// 주소를 찾지 못해도 장소명을 표시하고 좌표를 그대로 사용한다.
  var title: String { self.address ?? self.place.name }

  /// 교환 후에도 현재 위치를 선택한 시점의 좌표를 목적지로 사용할 수 있게 한다.
  ///
  /// - Parameter coordinate: 기기에서 확인한 좌표다.
  /// - Returns: 현재 위치를 나타내는 경로 지점이다.
  static func current(at coordinate: Coordinate) -> Self {
    /// 장소 검색 결과와 구별되는 기기 위치다.
    let place = Place(
      id: "walking-current-location",
      name: "현재 위치",
      category: "현재 위치",
      coordinate: coordinate,
      distanceMeters: nil,
      details: nil,
      recommendation: nil
    )

    return Self(place: place, isCurrentLocation: true)
  }
}

/// 경로 미리보기에서 두 지점의 좌표와 표시 주소를 한 번에 변경한다.
struct WalkingEndpoints {
  /// 마지막으로 확인한 출발지다.
  var origin: WalkingEndpoint
  /// 선택한 도착지다.
  var destination: WalkingEndpoint

  /// 두 지점의 주소와 장소 정보를 함께 바꾼다.
  mutating func swap() {
    (self.origin, self.destination) = (self.destination, self.origin)
  }

  /// 주소를 다시 검색하지 않고 선택한 장소의 좌표로 미리보기를 요청한다.
  var entry: WalkingRouteEntry {
    WalkingRouteEntry(origin: self.origin.place.coordinate, destination: self.destination.place)
  }
}
