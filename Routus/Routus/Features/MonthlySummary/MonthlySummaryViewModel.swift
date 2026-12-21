import Foundation

/// 서울 기준 월간 집계를 화면에 표시할 문구와 목록으로 변환한다.
struct MonthlySummaryViewModel {
  /// 한 줄에 표시할 항목의 이름과 값이다.
  struct Row {
    /// 통계 항목 또는 활동 유형 이름이다.
    let title: String
    /// 단위를 포함한 표시 값이다.
    let value: String
  }

  /// 같은 주제로 묶은 요약 항목이다.
  struct Section {
    /// 목록 위에 표시할 제목이다.
    let title: String
    /// 집계에 따라 표시할 항목이다.
    let rows: [Row]
  }

  /// 조회한 달의 서울 기준 시작 시각이다.
  let monthStart: Date
  /// 기기 시간대와 무관하게 표시할 연도와 월이다.
  let monthTitle: String
  /// 직접 완료한 활동이 없는지 나타낸다.
  let isEmpty: Bool
  /// 화면 상단의 완료 횟수 또는 빈 기록 안내다.
  let headline: String
  /// 현장 시간과 평균 또는 첫 활동을 위한 설명이다.
  let detail: String
  /// 활동 기록이 있을 때만 표시하는 방문과 지출 및 유형별 통계다.
  let sections: [Section]

  /// 전달받은 집계만 사용해 한 달의 화면을 구성한다.
  ///
  /// - Parameter summary: 활동 기록 화면에서 전달한 월간 집계다.
  init(summary: MonthlySummary) {
    self.monthStart = summary.monthStart
    /// 서울 자정이 다른 시간대에서 전달로 표시되지 않도록 한다.
    let formatter = DateFormatter()
    formatter.locale = Locale(identifier: "ko_KR")
    formatter.calendar = Calendar(identifier: .gregorian)
    formatter.timeZone = TimeZone(identifier: "Asia/Seoul")
    formatter.dateFormat = "yyyy년 M월"
    self.monthTitle = formatter.string(from: summary.monthStart)
    self.isEmpty = summary.completedCount == 0
    if self.isEmpty {
      self.headline = "완료한 활동이 없어요"
      self.detail = "활동을 마치면 이곳에서 시간과 지출을 확인할 수 있어요."
      self.sections = []
      return
    }

    self.headline = "활동 \(summary.completedCount)회 완료"
    self.detail = "현장 활동 \(summary.totalMinutes)분 · 평균 \(summary.averageMinutes)분"
    /// 입력하지 않은 금액을 무료로 계산하지 않는다.
    var expenses = [Row]()
    if summary.expenseCount == 0 {
      expenses.append(Row(title: "지출 합계", value: "입력한 지출 없음"))
    } else {
      /// 기기 설정과 관계없이 원 단위로 자릿수를 구분한다.
      let amount = summary.totalCostKRW.formatted(.number.locale(Locale(identifier: "ko_KR")))
      expenses.append(Row(title: "지출 합계", value: "\(amount)원"))
      expenses.append(Row(title: "지출 입력", value: "\(summary.expenseCount)회"))
      expenses.append(Row(title: "무료 활동", value: "\(summary.freeCount)회"))
    }

    /// 활동 기록 화면과 같은 이름으로 표시한다.
    let titles = [
      "rest": "휴식", "walk": "운동·산책", "solo": "혼자만의 시간", "food": "맛집 탐방",
      "date": "데이트", "culture": "문화·전시", "preview": "미리보기",
    ]

    /// 횟수가 많은 순서로 표시하고 동점은 코드순으로 정렬한다.
    let activities = summary.countsByActivityType
      .sorted { lhs, rhs in
        lhs.value == rhs.value ? lhs.key < rhs.key : lhs.value > rhs.value
      }
      .map { item in
        Row(title: titles[item.key] ?? item.key, value: "\(item.value)회")
      }

    self.sections = [
      Section(title: "방문", rows: [Row(title: "첫 방문 장소", value: "\(summary.firstVisitCount)곳")]),
      Section(title: "실제 지출", rows: expenses),
      Section(title: "활동 유형별 횟수", rows: activities),
    ]
  }
}
