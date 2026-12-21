import Foundation

/// AWS에서 대중교통 후보 전체를 한 번에 조회한다.
nonisolated struct URLSessionTransitRouteService {
  /// 경로 조회에 필요한 두 지점과 이동 수단이다.
  private struct Request: Encodable {
    /// 대중교통 후보 목록을 요청한다.
    let mode = "transit"
    /// 출발 좌표다.
    let origin: Coordinate
    /// 도착 좌표다.
    let destination: Coordinate
  }

  /// 제공자 순서대로 정리한 후보 목록이다.
  private struct Response: Decodable {
    /// 실패한 후보도 개별적으로 읽어 다음 후보를 보존한다.
    let routes: [Candidate]
  }

  /// 한 후보의 필드 타입 오류가 다른 후보까지 무효화하지 않게 한다.
  private struct Candidate: Decodable {
    /// 해석에 실패한 후보는 비워 둔다.
    let route: Route?

    /// 현재 후보만 독립적으로 해석한다.
    ///
    /// - Parameter decoder: 목록의 한 항목을 읽는 디코더다.
    init(from decoder: Decoder) {
      // 한 경로의 형식이 잘못돼도 나머지 경로를 표시한다.
      self.route = try? Route(from: decoder)
    }
  }

  /// 지도 미리보기에 사용할 전체 경로다.
  private struct Route: Decodable {
    /// 요청과 대조할 이동 수단이다.
    let mode: String
    /// 도보 환승을 포함한 거리(미터)다.
    let distanceMeters: Int
    /// 총 예상 시간(초)이다.
    let expectedTravelTimeSeconds: Int
    /// 경도와 위도 순으로 연결한 경로다.
    let coordinates: [[Double]]
    /// 대중교통에서는 비어 있어야 하는 도보 안내다.
    let guidance: [String]
    /// 다른 이동 수단의 정보가 섞이지 않았는지 검사한다.
    let driving: DrivingDetails?
    /// 환승과 요금 및 단계별 안내다.
    let transit: Details

    /// 구간을 임의로 생략하지 않고 후보 전체를 변환한다.
    ///
    /// - Returns: 표시 가능한 경로이며 필수 정보가 잘못되면 nil이다.
    var option: WalkingRoute? {
      guard
        self.mode == "transit",
        self.driving == nil,
        self.guidance.isEmpty,
        self.distanceMeters > 0,
        self.expectedTravelTimeSeconds > 0,
        self.transit.transfers >= 0,
        self.transit.steps.contains(where: { $0.kind != .walking }),
        self.transit.steps.allSatisfy({ $0.distance >= 0 && $0.time >= 0 })
      else {
        return nil
      }

      /// 원본 순서와 우회 구간을 유지한 지도 좌표다.
      var points: [Coordinate] = []
      for pair in self.coordinates {
        guard
          pair.count == 2
        else {
          return nil
        }

        /// 서버의 경도와 위도를 앱 순서로 바꾼 좌표다.
        let point = Coordinate(latitude: pair[1], longitude: pair[0])
        guard
          point.isRoutePoint
        else {
          return nil
        }

        if points.last != point {
          points.append(point)
        }
      }
      guard
        points.count >= 2
      else {
        return nil
      }

      return WalkingRoute(
        coordinates: points,
        distanceMeters: self.distanceMeters,
        expectedTravelTimeSeconds: self.expectedTravelTimeSeconds,
        transit: TransitDetails(
          transfers: self.transit.transfers,
          fare: self.transit.fare?.range,
          steps: self.transit.steps
        )
      )
    }
  }

  /// 서버에서 제공한 승하차 순서와 요금이다.
  private struct Details: Decodable {
    /// 제공자가 계산한 환승 횟수다.
    let transfers: Int
    /// 제공된 경우에만 표시할 요금이다.
    let fare: Fare?
    /// 환승 도보를 포함한 이동 단계다.
    let steps: [TransitDetails.Step]
  }

  /// 단일 요금은 양 끝이 같은 범위로 받는다.
  private struct Fare: Decodable {
    /// 최저 요금(원)이다.
    let min: Int
    /// 최고 요금(원)이다.
    let max: Int

    /// 무료를 보존하고 잘못된 범위는 표시하지 않는다.
    var range: ClosedRange<Int>? {
      guard
        self.min >= 0,
        self.min <= self.max
      else {
        return nil
      }

      return self.min...self.max
    }
  }

  /// 공통 오류 변환과 HTTP 요청을 담당한다.
  private let client: RoutusAPIClient

  /// 앱의 공통 서버 또는 검사 전용 세션을 사용한다.
  ///
  /// - Parameters:
  ///   - baseURL: AWS 서버의 기본 주소다.
  ///   - session: 경로 요청에 사용할 세션이다.
  init(baseURL: URL? = RoutusAPI.baseURL, session: URLSession = .shared) {
    self.client = RoutusAPIClient(baseURL: baseURL, session: session)
  }
}

/// 서버에서 대중교통 경로 후보를 조회한다.
nonisolated extension URLSessionTransitRouteService: RouteOptionsService {
  /// 사용자가 선택할 수 있는 모든 유효 경로를 반환한다.
  ///
  /// - Parameters:
  ///   - origin: 출발 좌표다.
  ///   - destination: 도착 좌표다.
  /// - Returns: 서버 순서를 유지한 경로 목록이다.
  /// - Throws: 취소, 통신 오류, 경로 없음 또는 전체 후보 해석 실패 시 발생한다.
  func routes(from origin: Coordinate, to destination: Coordinate) async throws -> [WalkingRoute] {
    try Task.checkCancellation()

    guard
      origin.isRoutePoint,
      destination.isRoutePoint,
      origin != destination
    else {
      throw ServiceError.noRoute
    }

    /// 좌표와 이동 수단만 전송한다.
    let body = Request(origin: origin, destination: destination)

    /// 후보별로 분리해 읽은 응답이다.
    let response: Response = try await self.client.post("routes/search", body: body)

    guard
      !response.routes.isEmpty
    else {
      throw ServiceError.noRoute
    }

    /// 잘못된 후보를 제거한 뒤에 화면에서 사용할 순번을 정한다.
    let options = response.routes.compactMap { $0.route?.option }

    try Task.checkCancellation()

    guard
      !options.isEmpty
    else {
      throw ServiceError.decoding
    }

    return options
  }
}
