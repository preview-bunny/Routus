import Foundation

/// 실제 출발지에서 확인한 도보 또는 사용자가 명시적으로 선택한 지역 기준 추정이다.
nonisolated struct ActivityRoutePlan: Equatable, Sendable {
  /// 시간을 계산할 때 적용한 출발지다.
  let origin: Coordinate
  /// 검색 지역과 구분하는 실제 활동 목적지다.
  let destination: Coordinate
  /// 서버의 검색 기준점과 도보 시간을 그대로 사용하는 경우에만 참이다.
  let isEstimated: Bool
  /// 실제 안내에 사용할 수 있는 도보 경로이며 지역 추정과 동일 지점은 nil이다.
  let route: WalkingRoute?

  /// 편도 도보 시간(초)이다.
  fileprivate let walkingSeconds: Int
  /// 현장 활동 시간(초)이다.
  fileprivate let activitySeconds: Int
  /// 영업 일정이 확인된 경우 최초 입장 가능 시각이다.
  fileprivate let earliestArrivalAt: Date?
  /// 서버가 영업 종료와 마지막 입장을 반영한 도착 상한이다.
  fileprivate let latestArrivalAt: Date
  /// 추천을 요청할 때 확정한 마감 시각이다.
  fileprivate let deadline: Date

  /// 결정 버튼 또는 저장 직전의 출발 시각에 맞춰 같은 마감으로 다시 판정한다.
  ///
  /// - Parameter departureAt: 경로 응답 시각과 별도로 호출자가 지정하는 출발 시각이다.
  /// - Returns: 도착과 종료 시각, 남은 초 및 입장이나 마감 위반 사유다.
  func timing(departureAt: Date) -> ActivityTiming {
    ActivityTiming(
      departureAt: departureAt,
      walkingSeconds: self.walkingSeconds,
      activitySeconds: self.activitySeconds,
      earliestArrivalAt: self.earliestArrivalAt,
      latestArrivalAt: self.latestArrivalAt,
      deadline: self.deadline
    )
  }

  /// 실제 경로가 있고 해당 시각에 활동이 가능한 경우에만 안내 경로를 제공한다.
  ///
  /// - Parameter departureAt: 안내를 시작할 출발 시각이다.
  /// - Returns: 실제 안내 가능 경로이며 재확인이나 조건 변경이 필요하면 nil이다.
  func guidanceRoute(departureAt: Date) -> WalkingRoute? {
    self.timing(departureAt: departureAt).isFeasible ? self.route : nil
  }
}

/// 위치 확인과 도보 재조회 실패를 구분해 상세 화면에서 재시도 방법을 결정한다.
enum ActivityRouteValidation {
  /// 현재 위치 기준으로 이동 시간을 확인했다. 결정 시점에 시간 조건을 검사해야 한다.
  case verified(ActivityRoutePlan)
  /// 지역 기준 추정임을 표시하고 사용자가 동의한 경우에만 대안을 사용한다.
  case requiresConfirmation(Failure, estimate: ActivityRoutePlan)
  /// 이전 즐겨찾기처럼 시간 제약을 확인할 수 없어 다시 추천을 받아야 한다.
  case requiresNewRecommendation

  /// 실제 출발지 기준 도보 시간을 확인하지 못한 원인이다.
  enum Failure: Equatable {
    /// 권한 또는 기기 위치를 확인할 수 없다.
    case location(LocationError)
    /// 현재 위치는 확인했으나 목적지로 가는 도보 경로를 얻지 못했다.
    case route(ServiceError)
  }
}

/// 추천 상세 한 곳에서 현재 기기 위치와 활동 장소 사이의 편도 도보를 다시 확인한다.
///
/// 상세 화면마다 별도 인스턴스를 사용한다. 저장, 알림 변경, 지도 전환은 호출자가 담당한다.
@MainActor
final class ActivityRouteValidator {
  /// 검색 기준 지역과 무관하게 현재 위치를 확인하는 서비스다.
  private let locationService: any LocationService
  /// 미리보기에서 선택한 이동 수단과 무관하게 도보 전용 서비스를 주입한다.
  private let walkingService: any WalkingRouteService

  /// 재시도 또는 화면 이탈 이후 이전 응답을 무시하기 위한 요청 번호다.
  private var generation = 0

  /// 추천 상세에서 사용할 위치 서비스와 도보 전용 서비스를 연결한다.
  ///
  /// - Parameters:
  ///   - locationService: 기기의 현재 위치를 조회하는 서비스다.
  ///   - walkingService: 활동 장소까지의 편도 도보를 조회하는 서비스다.
  init(locationService: any LocationService, walkingService: any WalkingRouteService) {
    self.locationService = locationService
    self.walkingService = walkingService
  }

  /// 상세 화면을 닫을 때 진행 중인 조회 결과를 무효화한다.
  func invalidate() {
    self.generation += 1
  }

  /// 최초 조회와 재시도 모두 현재 위치부터 다시 확인하며 추정을 자동 채택하지 않는다.
  ///
  /// - Parameters:
  ///   - place: 추천 활동과 실제 목적지 좌표를 포함하는 장소다.
  ///   - searchCenter: 기존 도보 시간을 계산한 검색 기준점이다.
  ///   - deadline: 최초 추천 요청에서 고정한 자투리 시간의 마감이다.
  /// - Returns: 실제 출발지 기준 계획, 확인이 필요한 추정 또는 재추천 필요 상태다.
  /// - Throws: 취소하거나 더 최근 요청이 시작된 경우 CancellationError를 던진다.
  func validate(
    place: Place,
    searchCenter: Coordinate,
    deadline: Date
  ) async throws -> ActivityRouteValidation {
    self.generation += 1
    /// 두 비동기 단계에서 같은 요청인지 확인할 번호다.
    let request = self.generation

    try Task.checkCancellation()

    guard
      let recommendation = place.recommendation,
      let activityID = recommendation.activityID,
      !activityID.isEmpty,
      let activity = recommendation.estimatedDurationSeconds,
      activity > 0,
      let walking = recommendation.walkingDurationSeconds,
      walking >= 0,
      let total = recommendation.totalDurationSeconds,
      total >= activity,
      total - activity == walking,
      let verified = recommendation.hoursVerified,
      !verified || recommendation.earliestArrivalAt != nil,
      let latest = recommendation.latestArrivalAt
    else {
      return .requiresNewRecommendation
    }

    /// 같은 활동의 입장 제약과 최초 마감을 유지하고 출발 기준만 바꾼다.
    ///
    /// - Parameters:
    ///   - origin: 실제 출발지 또는 검색 기준점이다.
    ///   - seconds: 해당 출발지에서의 편도 도보 시간(초)이다.
    ///   - route: 실제로 조회한 도보 경로다.
    ///   - estimated: 검색 기준점에서의 추정인지 나타낸다.
    /// - Returns: 결정 시각에 맞춰 다시 계산할 수 있는 계획이다.
    func plan(
      from origin: Coordinate,
      seconds: Int,
      route: WalkingRoute? = nil,
      estimated: Bool = false
    ) -> ActivityRoutePlan {
      ActivityRoutePlan(
        origin: origin,
        destination: place.coordinate,
        isEstimated: estimated,
        route: route,
        walkingSeconds: seconds,
        activitySeconds: activity,
        earliestArrivalAt: recommendation.earliestArrivalAt,
        latestArrivalAt: latest,
        deadline: deadline
      )
    }

    /// 확인을 받기 전에는 활동 결정에 사용할 수 없는 대안이다.
    let estimate = plan(from: searchCenter, seconds: walking, estimated: true)
    /// 검색 기준점 대신 기기에서 확인한 출발지다.
    let origin: Coordinate

    do {
      origin = try await self.locationService.currentCoordinate()
    } catch {
      try self.checkCurrent(request, error: error)
      return .requiresConfirmation(
        .location(error as? LocationError ?? .unavailable),
        estimate: estimate
      )
    }

    try self.checkCurrent(request)
    if origin == place.coordinate {
      return .verified(plan(from: origin, seconds: 0))
    }

    do {
      /// 목적지와 출발지가 다르면 시간 누락을 도보 0초로 사용하지 않는다.
      let route = try await self.walkingService.route(from: origin, to: place.coordinate)

      guard
        route.expectedTravelTimeSeconds > 0,
        route.coordinates.count >= 2,
        route.driving == nil,
        route.transit == nil
      else {
        throw ServiceError.noRoute
      }

      try self.checkCurrent(request)
      return .verified(plan(from: origin, seconds: route.expectedTravelTimeSeconds, route: route))
    } catch {
      try self.checkCurrent(request, error: error)
      return .requiresConfirmation(.route(error as? ServiceError ?? .network), estimate: estimate)
    }
  }

  /// 취소된 작업에서 늦게 온 성공이나 오류를 사용자 선택지로 바꾸지 않는다.
  ///
  /// - Parameters:
  ///   - request: 조회를 시작할 때의 요청 번호다.
  ///   - error: 서비스가 전달한 취소 여부를 확인할 오류다.
  /// - Throws: 현재 진행 중인 요청이 아니면 CancellationError를 던진다.
  private func checkCurrent(_ request: Int, error: Error? = nil) throws {
    try Task.checkCancellation()

    if request != self.generation || error is CancellationError
      || (error as? URLError)?.code == .cancelled {
      throw CancellationError()
    }
  }
}
