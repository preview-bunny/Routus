import Foundation

// MARK: - Response models

/// 카카오 도보·자전거 길찾기 API의 공통 응답이다.
nonisolated struct KakaoWalkingRouteResponse: Decodable {
  /// 경로 조회 결과 코드. 성공은 `OK`이고 응답에 없을 수도 있다.
  let status: String?
  /// 경로 정보. 조회가 성공해야 포함된다.
  let route: Route?

  /// 도보 경로의 요약과 구간 정보다.
  struct Route: Decodable {
    /// 경로의 총 거리와 총 소요 시간이다.
    let properties: Properties?
    /// 경로를 이루는 구간 목록이다.
    let legs: [Leg]?
  }

  /// 도보 경로의 총 거리와 총 소요 시간이다.
  struct Properties: Decodable {
    /// 총 거리이며 단위는 미터다.
    let totalDistance: Int?
    /// 총 소요 시간이며 단위는 초다.
    let totalTime: Int?
  }

  /// 도보 경로를 이루는 구간 한 개다.
  struct Leg: Decodable {
    /// 구간 안의 안내 단계 목록이다.
    let steps: [Step]?
  }

  /// 도보 경로 구간 안의 안내 단계 한 개다.
  struct Step: Decodable {
    /// 이 구간의 시작점에서 수행할 동작이다.
    let properties: StepProperties?
    /// 안내 단계가 지나는 좌표다.
    let path: Path?
  }

  /// 도보 안내에 필요한 구간별 부가 정보다.
  struct StepProperties: Decodable {
    /// 회전이나 횡단보도 등 해당 단계의 안내 문구다.
    let guidance: String?
  }

  /// 안내 단계가 지나는 좌표 목록이다.
  struct Path: Decodable {
    /// `[경도, 위도]` 쌍의 배열이다.
    let points: [[Double]]?
  }
}

/// 오프라인 검사에 사용하는 기존 카카오 원본 기록만 읽는다.
nonisolated enum RecordedWalkingRoute {
  /// 도보와 자전거의 공통 응답을 앱에서 표시할 경로로 바꾼다.
  ///
  /// - Parameter response: 서버에서 받은 응답.
  /// - Returns: 선택한 이동 수단의 경로다.
  /// - Throws: 너무 멀면 `routeTooFar`, 경로를 찾지 못하면 `noRoute`.
  nonisolated static func walkingRoute(
    from response: KakaoWalkingRouteResponse
  ) throws -> WalkingRoute {
    switch response.status {
    case nil, "OK":
      break
    case "TOO_FAR_AWAY":
      throw ServiceError.routeTooFar
    default:
      throw ServiceError.noRoute
    }

    guard
      let route = response.route
    else {
      throw ServiceError.noRoute
    }

    /// 구간 경계에서 같은 점을 두 번 기록하지 않은 경로다.
    var points: [Coordinate] = []
    /// 경로의 각 단계가 시작하는 지점과 안내 문구다.
    var guidance: [Int: String] = [:]
    for step in (route.legs ?? []).flatMap({ $0.steps ?? [] }) {
      /// 유효한 첫 좌표에만 구간 안내를 붙인다.
      var isFirst = true
      for pair in step.path?.points ?? [] where pair.count >= 2 {
        /// 응답의 경도와 위도 순서를 앱 좌표로 변환한다.
        let point = Coordinate(latitude: pair[1], longitude: pair[0])
        if points.last != point {
          points.append(point)
        }
        if isFirst, let text = step.properties?.guidance, !text.isEmpty {
          guidance[points.count - 1] = text
        }
        isFirst = false
      }
    }
    guard
      points.count >= 2
    else {
      throw ServiceError.noRoute
    }

    return WalkingRoute(
      coordinates: points,
      distanceMeters: route.properties?.totalDistance ?? 0,
      expectedTravelTimeSeconds: route.properties?.totalTime ?? 0,
      guidanceByIndex: guidance
    )
  }
}
