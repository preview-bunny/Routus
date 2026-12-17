import Foundation

/// 서버의 가상 장소 좌표와 선택적으로 내려받은 실제 응답을 검사한다.
extension Checks {
  /// 서버 데이터에서 검증에 사용하는 필드다.
  private struct Catalog: Decodable {
    /// 서버가 내려준 장소 목록이다.
    let places: [Location]

    /// 한 장소의 식별 정보와 위치다.
    struct Location: Decodable, Equatable {
      /// 서버의 고유 식별자다.
      let id: String
      /// 오류에 표시할 장소명이다.
      let name: String
      /// 위도(도)다.
      let latitude: Double
      /// 경도(도)다.
      let longitude: Double
    }
  }

  /// 같은 장소의 경로 응답인지 확인하기 위한 검사 자료다.
  private struct Sample: Decodable {
    /// 조회한 목적지다.
    let place: Catalog.Location
    /// 변환 전의 카카오 도보 응답이다.
    let response: KakaoWalkingRouteResponse
  }

  /// 성수역에서 모든 가상 장소로 향하는 표시선을 확인한다.
  ///
  /// - Throws: 장소나 응답이 누락되거나 핀 연결 또는 여백이 잘못되면 실패한다.
  static func checkDemoPlaces() throws {
    /// 실제 응답이 있으면 같은 요청을 반복하지 않고 해당 자료로 검증한다.
    let directory = ProcessInfo.processInfo.environment["ROUTUS_ROUTE_SAMPLES"]
    /// 검사 목록은 실서버 응답 또는 저장소의 백엔드 시연 데이터다.
    let file = directory.map { $0 + "/places.json" } ?? "../../backend/data/seongsu.json"
    /// 검사에 사용할 장소 목록이다.
    let catalog = try JSONDecoder().decode(
      Catalog.self,
      from: Data(contentsOf: URL(fileURLWithPath: file))
    )

    /// 기준점은 앱의 성수역 좌표다.
    let origin = MapCamera.defaultCenter
    /// 거리 구간별 검증한 장소 수다.
    var counts: [Int: Int] = [:]
    /// 양 끝에서 보조선이 필요한 장소 수다.
    var links = [0, 0]
    /// 중복 응답을 걸러내기 위한 장소 식별자다.
    var ids = Set<String>()

    for (index, place) in catalog.places.enumerated() where place.name.hasPrefix("[가상]") {
      try check(ids.insert(place.id).inserted, "중복 장소 \(place.name)")
      /// 실제 서버에서 사용하는 목적지 좌표다.
      let end = Coordinate(latitude: place.latitude, longitude: place.longitude)
      /// 실제 응답 또는 양쪽 끝을 10% 연장한 테스트용 직선이다.
      let points: [Coordinate]
      if let directory {
        /// 장소 응답 순번과 일치하는 도보 조회 결과다.
        let url = URL(fileURLWithPath: directory).appendingPathComponent("\(index).json")
        /// 요청 정보와 경로 원본이다.
        let sample = try JSONDecoder().decode(Sample.self, from: Data(contentsOf: url))
        try check(sample.place == place, "장소 순번 불일치 \(place.name)")
        /// 안내에 실제로 전달하는 카카오 도보 경로다.
        let route = try KakaoWalkingRouteService.walkingRoute(from: sample.response)
        points = route.coordinates
        if let output = ProcessInfo.processInfo.environment["ROUTUS_REPLAY_OUTPUT"] {
          try self.replayWalk(
            route: route,
            origin: origin,
            destination: end,
            file: URL(fileURLWithPath: output).appendingPathComponent(String(index))
          )
        }
      } else {
        points = [-0.1, 1.1].map { fraction in
          Coordinate(
            latitude: origin.latitude + (end.latitude - origin.latitude) * fraction,
            longitude: origin.longitude + (end.longitude - origin.longitude) * fraction
          )
        }
      }

      /// 화면에 그릴 파란 실선과 점선을 구한다.
      let path = MapRoutePath(origin: origin, destination: end, points: points)
      guard let line = path.displayPoints, let first = line.first, let last = line.last else {
        throw Failure(description: "경로 누락 \(place.name)")
      }

      try check(path.points == points, "원본 경로 손실 \(place.name)")
      try check(line.count >= 2 && first == origin, "출발 실선 누락 \(place.name)")
      try check(line[1] != origin, "출발점 중복 \(place.name)")
      for (side, pair) in [[origin, first], [last, end]].enumerated() {
        if pair[0] != pair[1] {
          try check(
            directory != nil && path.connections.contains(pair),
            "핀 연결 누락 \(place.name)"
          )
          links[side] += 1
        }
      }

      /// 거리별로 허용하는 자동 확대 상한이다.
      let limits = [100, 200, 500, 1_000]
        .filter { path.distanceMeters > Double($0) }.count
      /// 1킬로미터를 넘으면 기존 일반 경로의 확대 상한을 적용한다.
      let level = limits == 4 ? 17 : 19 - limits
      counts[level, default: 0] += 1

      for size in [CGSize(width: 320, height: 500), CGSize(width: 650, height: 320)] {
        for guidance in [false, true] {
          /// 안내 중에는 양쪽 지도 버튼 여백을 대칭으로 둔다.
          let side = guidance ? 76.0 : WalkingViewport.pinMargin
          /// 미리보기에서 오른쪽 버튼이 차지하는 폭(포인트)이다.
          let controls = guidance ? 0.0 : 48.0
          /// 카메라에 전달되는 경로 표시 범위다.
          let view = WalkingViewport(
            origin: origin,
            destination: end,
            points: points,
            size: size,
            top: 64,
            bottom: 110,
            side: side,
            controlsWidth: controls
          )
          try check(view.maximumLevel == level, "확대 단계 오류 \(place.name)")
          /// 남서쪽 경계다.
          let low = view.bounds[0]
          /// 북동쪽 경계다.
          let high = view.bounds[1]
          for point in line + [origin, end] {
            /// 화면 왼쪽에서부터 거리(포인트)다.
            let x = size.width * (point.longitude - low.longitude)
              / (high.longitude - low.longitude)
            /// 화면 위에서부터 거리(포인트)다.
            let y = size.height * (high.latitude - point.latitude) / (high.latitude - low.latitude)
            try check(x >= side - 0.01 && x <= size.width - side - controls + 0.01, place.name)
            try check(y >= 63.99 && y <= size.height - 109.99, place.name)
          }
        }
      }
    }

    try check(!ids.isEmpty, "가상 장소 누락")
    /// 실제 응답과 가상 직선의 검사 결과를 구분한다.
    let source = directory == nil ? "모의 직선" : "카카오 응답"
    print("\(source) \(ids.count)곳, 확대 상한별 \(counts), 출발·도착 점선 \(links)")
  }
}
