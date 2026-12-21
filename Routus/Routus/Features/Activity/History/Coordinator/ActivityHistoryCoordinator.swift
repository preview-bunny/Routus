import UIKit

/// 마이페이지와 기록 목록에서 같은 실행 저장소를 사용하게 한다.
final class ActivityHistoryCoordinator {
  /// 활동 기록에서 선택한 월간 집계를 스토리보드 전환에 전달한다.
  ///
  /// - Parameters:
  ///   - screen: 내 활동 기록 화면이다.
  ///   - store: 마이페이지의 활동 저장소다.
  ///   - onFindFirstActivity: 완료 기록이 없는 달에 추천 조건을 여는 동작이다.
  func prepare(
    _ screen: ActivityHistoryViewController,
    store: FileActivityStore,
    onFindFirstActivity: (() -> Void)?
  ) {
    screen.viewModel = ActivityHistoryViewModel(store: store, date: Date())
    screen.onFindFirstActivity = onFindFirstActivity
    screen.onShowMonth = { [weak screen] summary, _ in
      screen?.performSegue(withIdentifier: "showMonth", sender: summary)
    }
    screen.hidesBottomBarWhenPushed = true
  }

  /// 처음 전달한 월과 같은 달의 기록을 화면 복귀 시 다시 집계한다.
  ///
  /// - Parameters:
  ///   - screen: 스토리보드에서 연결한 월간 요약 화면이다.
  ///   - summary: 기록 목록에서 선택한 월의 집계다.
  ///   - store: 기록 목록과 공유하는 저장소다.
  ///   - onFindFirstActivity: 빈 화면에서 추천 조건을 여는 동작이다.
  static func prepareMonth(
    _ screen: MonthlySummaryViewController,
    summary: MonthlySummary,
    store: FileActivityStore,
    onFindFirstActivity: (() -> Void)?
  ) {
    screen.summaryForMonth = { store.monthlySummary(containing: $0) }
    screen.onFindFirstActivity = onFindFirstActivity
    screen.configure(with: summary)
  }
}
