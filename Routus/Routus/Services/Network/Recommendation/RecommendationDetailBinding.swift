import Foundation

/// 한 화면의 선택과 검색 전체가 공유하는 세션을 연결한다.
///
/// 상세 위에 절약 대안을 열어도 화면마다 별도의 관찰자를 유지한다.
/// 실제로 보이는 화면만 세션을 구독하고 요청할 수 있다.
@MainActor
final class RecommendationDetailBinding {
  /// 최초 추천과 절약 대안이 공유하는 검색이다.
  private let session: RecommendationDetailSession
  /// 이 화면에 표시할 장소와 활동이다.
  private let place: Place
  /// 현재 화면이 선택되어 있는 동안만 요청을 허용한다.
  private var isActive = false
  /// 화면에서 약한 참조로 등록하는 설명 영역 갱신 함수다.
  var onChange: ((RecommendationDetailState) -> Void)?
  /// 화면을 다시 연결할 때도 현재 선택의 상태만 읽는다.
  var state: RecommendationDetailState { self.isActive ? self.session.state : .basic }

  /// 화면을 준비할 때는 네트워크 요청을 시작하지 않는다.
  ///
  /// - Parameters:
  ///   - session: 현재 검색의 상세 세션이다.
  ///   - place: 해당 화면의 추천 대상이다.
  init(session: RecommendationDetailSession, place: Place) {
    self.session = session
    self.place = place
  }

  /// 화면 전환 완료 후 저장된 설명을 복원하거나 처음 선택한 활동을 조회한다.
  func activate() {
    guard
      !self.isActive
    else {
      self.refresh()
      return
    }

    self.isActive = true
    self.session.onChange = { [weak self] state in self?.onChange?(state) }
    self.session.open(self.place)
  }

  /// 화면을 떠날 때 현재 구독과 요청만 종료하고 검색 캐시는 유지한다.
  func deactivate() {
    guard self.isActive else { return }

    self.isActive = false
    self.session.onChange = nil
    self.session.close()
    self.onChange?(.basic)
  }

  /// 표시 중인 설명을 다시 요청한다. 기존 목록 검색은 반복하지 않는다.
  func retry() {
    guard self.isActive else { return }

    self.session.retry()
  }

  /// 기존 일정 갱신 시각에 선택과 비교의 만료 여부를 다시 확인한다.
  func refresh() {
    guard self.isActive else { return }

    self.session.refresh()
  }
}
