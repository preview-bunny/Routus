import Foundation

/// 공통 추천 응답부터 도보 재검증, 시간 판정, 기기 알림 변경까지 한 실행으로 검사한다.
@main
enum IntegrationChecks {
  /// 저장소가 읽고 쓰는 일정 단위다.
  typealias Schedule = ActivityRouteRescheduler.Schedule

  /// 파일로 제공되는 추천 응답을 실제 앱의 해석기로 읽는다.
  ///
  /// - Returns: 고정 시각, 검색 기준점, 마감과 추천 장소다.
  /// - Throws: 공통 사례의 요청이나 응답 형식이 달라지면 오류를 전달한다.
  static func fixture() throws -> (Date, Coordinate, Date, Place) {
    /// 검색 API 호출 없이 재생하는 개발용 공통 사례다.
    let url = URL(fileURLWithPath: "docs/specs/recommendation-cases.json")
    /// 입력과 응답이 짝을 이루는 저장 장소 추천 사례를 선택한다.
    let json = try JSONSerialization.jsonObject(with: Data(contentsOf: url))
    /// 서울 시각을 절대 시각으로 읽는다.
    let parser = ISO8601DateFormatter()
    guard
      let root = json as? [String: Any],
      let clock = root["clock"] as? String,
      let start = parser.date(from: clock),
      let request = root["savedRequest"] as? [String: Any],
      let coordinates = request["center"],
      let preferences = request["recommendationPreferences"] as? [String: Any],
      let limit = preferences["deadline"] as? String,
      let deadline = parser.date(from: limit),
      let cases = root["cases"] as? [[String: Any]],
      let saved = cases.first(where: { $0["id"] as? String == "saved" }),
      let status = saved["status"] as? Int,
      let body = saved["body"]
    else {
      throw PlaceSearchError.invalidRequest
    }

    /// 검색 기준점과 실제 출발지를 구별한다.
    let center = try JSONDecoder().decode(
      Coordinate.self,
      from: JSONSerialization.data(withJSONObject: coordinates)
    )

    /// 추천 필수값과 합계를 실제 서버 응답과 동일하게 검증한다.
    let response = try PlaceSearchResponse.decode(
      status: status,
      data: JSONSerialization.data(withJSONObject: body),
      requiresActivity: true
    )

    guard
      let place = response.places.first
    else {
      throw PlaceSearchError.invalidRecommendation
    }

    return (start, center, deadline, place)
  }

  /// 같은 활동에 서로 다른 기기 위치 기준 도보 시간을 재현한다.
  ///
  /// - Parameters:
  ///   - place: 공통 응답에서 읽은 추천 장소다.
  ///   - center: 추천 당시의 검색 기준점이다.
  ///   - deadline: 새 경로를 받더라도 바뀌지 않는 최초 마감이다.
  ///   - seconds: 실제 출발지에서 재조회한 것으로 가정할 도보 시간(초)이다.
  /// - Returns: 도보 재검증을 통과한 경로와 제약이다.
  /// - Throws: 조회가 취소되거나 실제 경로를 얻지 못하면 오류를 전달한다.
  static func plan(
    place: Place,
    center: Coordinate,
    deadline: Date,
    seconds: Int
  ) async throws -> ActivityRoutePlan {
    /// 검색 기준점과 다른 성수역 출발 좌표를 제공한다.
    let location = LocationStub()
    location.origin = Coordinate(latitude: 37.54444, longitude: 127.05611)

    /// ③의 저장소 유무와 관계없이 실제 도보 검증기를 거친다.
    let validator = ActivityRouteValidator(
      locationService: location,
      walkingService: WalkingStub(seconds: seconds)
    )

    guard
      case .verified(let plan) = try await validator.validate(
        place: place,
        searchCenter: center,
        deadline: deadline
      )
    else {
      throw ServiceError.noRoute
    }

    precondition(plan.origin != center && !plan.isEstimated)
    return plan
  }

  /// 지역 기준 25분인 활동에 현 위치의 경로를 반영하고 같은 실행의 알림만 교체한다.
  ///
  /// - Throws: 실제 앱의 데이터 해석, 조회, 일정 변경 중 발생한 오류를 전달한다.
  static func main() async throws {
    /// 고정 서울 시각 14시와 14시 30분 마감을 사용한다.
    let (start, center, deadline, place) = try self.fixture()

    /// 검색 당시 도보는 5분이며 현장 활동은 20분이다.
    let original = try await self.plan(
      place: place,
      center: center,
      deadline: deadline,
      seconds: 300
    )

    /// 최초 결정을 기준으로 종료와 알림을 고정한다.
    let timing = original.timing(departureAt: start)
    precondition(timing.remainingSeconds == 300)
    precondition(place.recommendation?.estimatedCostKRWPerPerson == 4_500)
    /// 하나의 실행에만 사용할 알림이다.
    let reminder = ActivityReminder(executionID: UUID(), endAt: timing.endAt, deadline: deadline)

    /// 이전 요청을 덮어쓰는지 확인할 저장된 일정이다.
    var saved = Schedule(
      requestID: UUID(),
      destination: place.coordinate,
      origin: original.origin,
      isEstimated: false,
      timing: timing,
      reminder: reminder
    )

    /// 시스템 권한을 요청하지 않는 기기 대역이다.
    let device = TestCenter()
    /// 테스트에서도 실제 서비스가 달력 알림을 만든다.
    let notifications = LocalActivityNotificationService(center: device, now: { start })

    /// 저장 직후 최초 알림을 등록한다.
    let status = await notifications.schedule(reminder, executionID: reminder.executionID)

    precondition(status == .scheduled && device.dates == [reminder.identifier: timing.endAt])
    /// 실제 승인 전까지 예약을 보존하는 변경 처리기다.
    let scheduler = ActivityRouteRescheduler(notifications: notifications, now: { start })

    /// 최종 입장과 종료 마감을 동시에 1초 초과한다.
    let late = try await self.plan(place: place, center: center, deadline: deadline, seconds: 601)

    guard
      case .blocked(let blocked) = scheduler.review(
        previous: saved,
        plan: late,
        departureAt: start
      )
    else {
      preconditionFailure("1초 초과 경로를 승인함")
    }

    precondition(blocked.remainingSeconds == -1)
    precondition(device.dates[reminder.identifier] == timing.endAt)

    /// 마지막 입장과 종료 마감 정각은 둘 다 포함한다.
    let exact = try await self.plan(place: place, center: center, deadline: deadline, seconds: 600)

    guard
      case .ready(let change) = scheduler.review(
        previous: saved,
        plan: exact,
        departureAt: start
      )
    else {
      preconditionFailure("마감 경계 경로 거절")
    }
    guard
      case .applied(_, .scheduled) = try await scheduler.apply(
        change,
        approved: true,
        current: { saved },
        save: { saved = $0 }
      )
    else {
      preconditionFailure("시간 변경 후 알림 교체 실패")
    }

    precondition(saved.timing.endAt == deadline && device.dates == [reminder.identifier: deadline])
    print("추천 응답 → 도보 재검증 → 마감 1초 초과 차단 → 정각 승인 및 단일 예약 통과")

    #if ACTIVITY_STORE
    /// 앱의 실제 저장 파일과 분리된 임시 경로다.
    let folder = URL(fileURLWithPath: CommandLine.arguments[1])

    try await self.checkStore(folder: folder, place: place, center: center, start: start)

    #if ACTIVITY_NAVIGATION
    try await self.checkNavigation(folder: folder, place: place, center: center, start: start)
    #endif
    #endif
  }
}
