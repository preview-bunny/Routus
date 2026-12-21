import Foundation

/// 상세 진입 때 위치 권한과 재시도 결과를 제어한다.
private final class LocationStub {
  /// 다음 위치 조회에 전달할 결과다.
  var result: Result<Coordinate, LocationError> = .failure(.denied)
}

/// 시스템 권한 창 없이 출발지 확인을 재현한다.
extension LocationStub: LocationService {
  /// 미리 지정한 출발지로 응답한다.
  ///
  /// - Returns: 테스트가 선택한 현재 위치다.
  /// - Throws: 위치 권한 거부 또는 조회 오류를 전달한다.
  func currentCoordinate() async throws -> Coordinate {
    try self.result.get()
  }
}

/// 먼저 시작한 요청을 보류하고 다음 요청부터 응답할 수 있는 모의 도보 서비스다.
private actor WalkingStub {
  /// 다음 응답의 이동 시간(초)이며 nil이면 네트워크 오류를 전달한다.
  private var seconds: Int?
  /// 이전 조회를 보류할지 나타낸다.
  private var pause = false
  /// 보류 중인 요청을 재개할 지점이다.
  private var continuation: CheckedContinuation<Void, Never>?
  /// 실제로 경로 서비스가 호출된 횟수다.
  private(set) var count = 0

  /// 다음 요청의 모의 응답을 지정한다.
  ///
  /// - Parameters:
  ///   - seconds: 응답 도보 시간(초)이며 nil이면 조회 실패다.
  ///   - pause: 외부에서 재개할 때까지 응답을 보류할지 나타낸다.
  func prepare(seconds: Int?, pause: Bool = false) {
    self.seconds = seconds
    self.pause = pause
  }

  /// 요청이 시작되기 전에 재시도하지 않도록 기다린다.
  func waitForPending() async {
    /// 조회가 시작되지 않아도 무한 대기하지 않도록 제한한다.
    let limit = ContinuousClock.now + .seconds(3)
    while self.continuation == nil {
      precondition(.now < limit, "경로 조회 대기 시간 초과")

      await Task.yield()
    }
  }

  /// 이전 조회의 성공이나 오류를 새 요청보다 늦게 전달한다.
  func resume() {
    self.continuation?.resume()
    self.continuation = nil
  }
}

/// 전달된 출발지와 목적지를 경로에 그대로 기록한다.
extension WalkingStub: WalkingRouteService {
  /// 실제 API 호출 없이 조회 시점의 응답을 재생한다.
  ///
  /// - Parameters:
  ///   - origin: 도보 출발 좌표다.
  ///   - destination: 실제 활동 장소 좌표다.
  /// - Returns: 출발지와 목적지를 잇는 모의 도보 경로다.
  /// - Throws: 실패가 지정되면 네트워크 오류를 던진다.
  func route(from origin: Coordinate, to destination: Coordinate) async throws -> WalkingRoute {
    self.count += 1
    /// 다음 재시도의 영향을 받지 않는 이번 조회 시간(초)이다.
    let duration = self.seconds
    if self.pause {
      await withCheckedContinuation { self.continuation = $0 }
    }
    guard
      let duration
    else {
      throw ServiceError.network
    }

    return WalkingRoute(
      coordinates: [origin, destination],
      distanceMeters: 350,
      expectedTravelTimeSeconds: duration
    )
  }
}

/// 공통 추천 예시의 지역 추정과 기기 위치 기준 재검증을 비교한다.
@main
private enum Checks {
  /// 저장한 곳 예시에서 온기 커피룸의 활동 제약을 읽는다.
  ///
  /// - Returns: 20분 활동과 5분 도보 추정이 포함된 장소다.
  /// - Throws: 공통 예시 파일을 읽거나 추천을 해석하지 못하면 오류를 전달한다.
  static func sample() throws -> Place {
    /// 서버 담당자가 관리하는 공통 예시 파일이다.
    let file = URL(fileURLWithPath: "docs/specs/recommendation-cases.json")
    /// 실패 사례나 다른 응답 형식은 이 검사에서 해석하지 않는다.
    let document = try JSONSerialization.jsonObject(with: Data(contentsOf: file))
    guard
      let root = document as? [String: Any],
      let cases = root["cases"] as? [[String: Any]],
      let saved = cases.first(where: { $0["id"] as? String == "saved" }),
      let status = saved["status"] as? Int,
      let body = saved["body"]
    else {
      preconditionFailure("saved 사례 없음")
    }

    /// 앱과 동일한 응답 검증기를 통과한 추천 장소다.
    let response = try PlaceSearchResponse.decode(
      status: status,
      data: JSONSerialization.data(withJSONObject: body),
      requiresActivity: true
    )

    guard
      let place = response.places.first
    else {
      preconditionFailure("추천 장소 없음")
    }

    return place
  }

  /// 경로 재조회, 사용자 확인, 만료와 늦은 응답을 검사한다.
  ///
  /// - Throws: 예시 로딩 또는 취소되지 않아야 할 조회가 실패하면 오류를 전달한다.
  static func main() async throws {
    /// 검색 기준 좌표다.
    let center = Coordinate(latitude: 37.544628, longitude: 127.055983)
    /// 기기에서 확인한 다른 출발지다.
    let origin = Coordinate(latitude: 37.544440, longitude: 127.056110)
    /// 고정 서울 시각 오후 2시다.
    let start = ISO8601DateFormatter().date(from: "2026-12-22T14:00:00+09:00")!
    /// 같은 검색에서 변경되지 않는 30분 마감이다.
    let deadline = start.addingTimeInterval(1_800)
    /// 실제 공통 응답의 추천 장소다.
    let place = try self.sample()
    /// 권한 거부부터 시작하는 위치 서비스다.
    let location = LocationStub()
    /// 도보 조회 성공과 실패를 제어하는 서비스다.
    let walking = WalkingStub()
    /// 같은 화면의 모든 요청에서 공유할 검증기다.
    let validator = ActivityRouteValidator(locationService: location, walkingService: walking)

    /// 같은 조건을 유지하고 출발지부터 다시 확인한다.
    ///
    /// - Returns: 현재 출발지의 검증 상태다.
    /// - Throws: 이전 조회가 무효화되면 취소 오류를 전달한다.
    func validate() async throws -> ActivityRouteValidation {
      try await validator.validate(place: place, searchCenter: center, deadline: deadline)
    }

    /// 신규 추천 정보가 없는 기존 저장 장소는 실제 출발지를 요청하기 전에 거른다.
    let oldPlace = Place(
      id: place.id,
      name: place.name,
      category: place.category,
      coordinate: place.coordinate,
      distanceMeters: nil,
      details: nil,
      recommendation: nil
    )

    guard
      case .requiresNewRecommendation = try await validator.validate(
        place: oldPlace,
        searchCenter: center,
        deadline: deadline
      )
    else {
      preconditionFailure("시간 정보가 없는 장소를 확정함")
    }

    /// 권한 거부를 도보 서비스 오류와 구분한다.
    let denied = try await validate()

    guard
      case .requiresConfirmation(.location(.denied), let estimate) = denied
    else {
      preconditionFailure("위치 거부 시 추정 사용 확인 누락")
    }

    precondition(estimate.origin == center && estimate.isEstimated)
    precondition(estimate.timing(departureAt: start).remainingSeconds == 300)
    precondition(estimate.guidanceRoute(departureAt: start) == nil)
    location.result = .success(place.coordinate)
    guard
      case .verified(let here) = try await validate()
    else {
      preconditionFailure("출발지와 목적지가 같음")
    }

    precondition(here.timing(departureAt: start).walkingSeconds == 0 && here.route == nil)

    /// 위치 거부와 동일 위치에서는 경로 API를 호출하지 않는다.
    let calls = await walking.count

    precondition(calls == 0)

    location.result = .success(origin)
    guard
      case .requiresConfirmation(.route(.network), let fallback) = try await validate()
    else {
      preconditionFailure("도보 조회 실패 시 선택지 누락")
    }

    precondition(fallback == estimate)

    await walking.prepare(seconds: 0)

    guard
      case .requiresConfirmation(.route(.noRoute), _) = try await validate()
    else {
      preconditionFailure("서로 다른 좌표의 도보 시간 누락")
    }

    await walking.prepare(seconds: 420)

    guard
      case .verified(let plan) = try await validate()
    else {
      preconditionFailure("도보 재시도 실패")
    }

    precondition(!plan.isEstimated && plan.origin == origin)
    precondition(plan.guidanceRoute(departureAt: start)?.coordinates == [origin, place.coordinate])
    precondition(plan.timing(departureAt: start).remainingSeconds == 180)
    precondition(plan.timing(departureAt: start.addingTimeInterval(180)).isFeasible)
    /// 저장 직전 1초가 더 흘렀다면 출발 가능 상태가 바뀐다.
    let delayed = start.addingTimeInterval(181)
    precondition(plan.timing(departureAt: delayed).violation == .afterDeadline)
    precondition(plan.guidanceRoute(departureAt: delayed) == nil)

    for duration in [300, nil] {
      await walking.prepare(seconds: duration, pause: true)

      /// 새 조회나 화면 종료보다 늦게 끝날 이전 요청이다.
      let previous = Task { try await validate() }

      await walking.waitForPending()

      if duration != nil {
        await walking.prepare(seconds: 720)

        guard
          case .verified(let longer) = try await validate()
        else {
          preconditionFailure("새 요청이 적용되지 않음")
        }

        precondition(longer.timing(departureAt: start).remainingSeconds == -120)
      } else {
        validator.invalidate()
      }

      await walking.resume()

      do {
        _ = try await previous.value

        preconditionFailure("무효화된 응답이 반영됨")
      } catch is CancellationError {}
    }
    print("활동 도보 재검증 통과 · 위치, 추정 확인, 재시도, 마감, 늦은 응답")
  }
}
