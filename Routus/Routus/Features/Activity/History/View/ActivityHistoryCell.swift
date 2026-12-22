import UIKit

/// 이달 집계와 방문별 완료 내역을 표시하는 공통 행이다.
final class ActivityHistoryCell: UITableViewCell {
  /// 완료 횟수 또는 활동명이다.
  @IBOutlet weak var titleLabel: UILabel!
  /// 평균 시간 또는 장소와 완료 시각이다.
  @IBOutlet weak var subtitleLabel: UILabel!
  /// 지출과 현장 시간 내역이다.
  @IBOutlet weak var detailLabel: UILabel!
  /// 활동 유형별 횟수 또는 현재 평가다.
  @IBOutlet weak var ratingLabel: UILabel!
}
