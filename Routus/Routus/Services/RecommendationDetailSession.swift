import Foundation

/// 기본 장소 정보와 독립적으로 표시할 상세 설명 영역의 상태다.
enum RecommendationDetailState: Equatable {
  /// 상세 설명을 요청할 근거가 없거나 선택을 종료했다.
  case basic
  /// 기본 정보와 결정 버튼을 유지하고 설명 영역만 기다린다.
  case loading
  /// 현재 선택과 표시 조건을 통과한 설명이다.
  case loaded(RecommendationDetail)
  /// 기존 짧은 이유와 상세 설명 재시도 버튼을 표시할 수 있다.
  case retryable
  /// 활동 가능 시간이 지나 기존 시간 재설정 흐름을 사용한다.
  case expired
}

/// 한 검색 동안 공유하며 상세 화면이 열려 있는 동안만 선택을 유지한다.
///
/// 검색에 성공하면 새 인스턴스를 만들고 더보기나 지도 복귀에는 같은 인스턴스를 사용한다.
/// 새 검색 결과로 교체할 때 이전 세션의 reset()을 호출한다.
@MainActor
final class RecommendationDetailSession {
  /// 선택과 비교를 검증하고 같은 검색의 성공 응답을 저장한다.
  private let cache: RecommendationDetailCache
  /// 검색 중 현재 표시하는 상세 대상이다.
  private var selection: Place?
  /// 마지막으로 반영한 취향 사용 동의다.
  private var consent: Bool
  /// 현재 선택의 설명을 기다리는 작업이다.
  private var task: Task<Void, Never>?
  /// 설명 변경을 화면에 전달한다. 화면은 약한 참조로 연결한다.
  var onChange: ((RecommendationDetailState) -> Void)?
  /// 최초 연결 시에도 읽을 수 있는 현재 표시 상태다.
  private(set) var state = RecommendationDetailState.basic {
    didSet {
      if self.state != oldValue {
        self.onChange?(self.state)
      }
    }
  }

  /// 전체 검색 결과를 보관하며 상세 진입 전에는 전송하지 않는다.
  ///
  /// - Parameters:
  ///   - service: 검색 서비스가 제공한 상세 통신 또는 모의 서비스다.
  ///   - response: 처음 표시한 장소와 아직 펼치지 않은 후보를 모두 포함한 응답이다.
  ///   - deadline: 최초 검색에서 정한 활동 종료 시각이다.
  ///   - allowPersonalization: 현재 기기의 취향 반영 동의 여부다.
  ///   - now: 선택과 비교의 만료를 판정할 시각이다.
  init?(
    service: (any RecommendationDetailService)?,
    response: PlaceSearchResponse,
    deadline: Date,
    allowPersonalization: Bool = false,
    now: @escaping () -> Date = { Date() }
  ) {
    guard
      let service,
      response.detailContext != nil,
      !response.places.isEmpty
    else {
      return nil
    }

    self.consent = allowPersonalization
    self.cache = RecommendationDetailCache(service: service, now: now)
    self.cache.replaceSearch(
      response,
      deadline: deadline,
      allowPersonalization: allowPersonalization
    )
  }

  /// 선택을 바꿀 때 이전 응답을 차단하고 저장된 설명은 즉시 표시한다.
  ///
  /// - Parameter place: 카드, 마커 또는 절약 대안에서 선택한 장소다.
  func open(_ place: Place) {
    if self.selection == place {
      self.refresh()
      return
    }
    self.cancel()
    self.selection = place
    self.load(place)
  }

  /// 현재 선택에 일시적인 오류가 있을 때만 상세 요청을 반복한다.
  func retry() {
    guard self.state == .retryable, let place = self.selection else { return }

    self.load(place)
  }

  /// 상세를 닫고 검색 결과와 성공한 설명은 유지한다.
  func close() {
    self.cancel()
    self.selection = nil
    self.state = .basic
  }

  /// 검색 종료 시 서명과 저장된 설명까지 모두 폐기한다.
  func reset() {
    self.cache.reset()
    self.close()
  }

  /// 숨김 변경은 비교만 다시 검사하며 동의 변경 시 기존 설명을 폐기한다.
  ///
  /// - Parameters:
  ///   - hiddenPlaceIDs: 현재 검색에서 숨긴 전체 장소 ID다.
  ///   - allowPersonalization: 현재 기기의 취향 반영 동의 여부다.
  func update(hiddenPlaceIDs: Set<String>, allowPersonalization: Bool) {
    /// 동의가 바뀌면 진행 중인 이전 설명도 무효가 된다.
    let changed = self.consent != allowPersonalization
    self.consent = allowPersonalization
    self.cache.update(hiddenPlaceIDs: hiddenPlaceIDs, allowPersonalization: allowPersonalization)
    guard let place = self.selection else { return }

    if hiddenPlaceIDs.contains(place.id) {
      self.close()
    } else if changed, self.state != .expired {
      self.cancel()
      self.load(place)
    } else {
      self.refresh()
    }
  }

  /// 시간 갱신과 복귀 시 추가 전송 없이 비교와 선택의 유효성을 재검사한다.
  func refresh() {
    guard let place = self.selection, self.state != .expired else { return }

    do {
      if let detail = try self.cache.validatedDetail(for: place) {
        self.state = .loaded(detail)
      }
    } catch {
      self.cancel()
      self.handle(error)
    }
  }

  /// 이전 선택을 기다리는 작업을 취소한다.
  private func cancel() {
    self.task?.cancel()
    self.task = nil
  }

  /// 저장된 응답이 없는 유효한 선택만 비동기로 요청한다.
  ///
  /// - Parameter place: 설명을 표시할 장소다.
  private func load(_ place: Place) {
    do {
      if let detail = try self.cache.validatedDetail(for: place) {
        self.state = .loaded(detail)
        return
      }
    } catch {
      self.handle(error)
      return
    }

    self.task = Task { [weak self, cache] in
      do {
        /// 응답이 도착한 시점의 시간과 숨김을 반영한 설명이다.
        let detail = try await cache.detail(for: place)

        guard !Task.isCancelled else { return }

        self?.state = .loaded(detail)
      } catch {
        guard !Task.isCancelled else { return }

        self?.handle(error)
      }
    }
    self.state = .loading
  }

  /// 재시도로 해결할 수 없는 상태를 일시 실패와 구분한다.
  ///
  /// - Parameter error: 캐시 검증 또는 통신에서 발생한 오류다.
  private func handle(_ error: Error) {
    switch error {
    case RecommendationDetailError.expired: self.state = .expired
    case RecommendationDetailError.invalidRequest, is CancellationError: self.state = .basic
    default: self.state = .retryable
    }
  }
}
