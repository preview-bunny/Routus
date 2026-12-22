import UIKit

/// 일반 상세와 추천 상세에서 긴 소개글을 접거나 펼쳐 보여 준다.
final class PlaceSummaryView: UIStackView {
  /// 접힌 상태에서 표시할 최대 줄 수다.
  private static let previewLines = 4

  /// 전체 소개 원문을 유지하는 레이블이다.
  @IBOutlet private weak var summaryLabel: UILabel!
  /// 미리보기보다 긴 소개에만 표시하는 버튼이다.
  @IBOutlet private weak var toggleButton: UIButton!

  /// 소개가 바뀌면 이전 장소의 펼침 상태를 초기화한다.
  ///
  /// - Parameter text: 화면에 표시할 소개다. 없으면 영역 전체를 숨긴다.
  func configure(text: String?) {
    self.isHidden = text == nil
    guard self.summaryLabel.text != text || self.toggleButton.isSelected else { return }

    self.summaryLabel.text = text
    self.setExpanded(false)
  }

  /// 현재 너비와 글꼴로 한 줄 더 표시할 때 높이가 늘어나는지 확인한다.
  override func layoutSubviews() {
    super.layoutSubviews()
    guard !self.isHidden, self.bounds.width > 0 else { return }

    /// 긴 원문 전체를 재지 않고 다섯 번째 줄까지만 비교한다.
    let bounds = CGRect(x: 0, y: 0, width: self.bounds.width, height: .greatestFiniteMagnitude)

    /// 접었을 때 필요한 높이다.
    let preview = self.summaryLabel.textRect(
      forBounds: bounds,
      limitedToNumberOfLines: Self.previewLines
    )

    /// 미리보기 다음 줄까지 포함한 높이다.
    let extended = self.summaryLabel.textRect(
      forBounds: bounds,
      limitedToNumberOfLines: Self.previewLines + 1
    )

    /// 현재 크기에서 소개 전체를 바로 읽을 수 있는지 나타낸다.
    let fits = extended.height <= preview.height
    if self.toggleButton.isHidden != fits {
      self.toggleButton.isHidden = fits
    }
  }

  /// 다른 상세 정보는 유지하면서 소개 길이만 전환한다.
  @IBAction private func toggleSummary() {
    self.setExpanded(!self.toggleButton.isSelected)
  }

  /// 표시 줄 수와 버튼의 다음 동작을 함께 갱신한다.
  ///
  /// - Parameter expanded: 소개 전체를 보여 주면 참이다.
  private func setExpanded(_ expanded: Bool) {
    self.summaryLabel.numberOfLines = expanded ? 0 : Self.previewLines
    self.toggleButton.isSelected = expanded
    self.toggleButton.configuration?.title = expanded ? "접기" : "더보기"
    self.toggleButton.accessibilityLabel = expanded ? "장소 소개 접기" : "장소 소개 더보기"
    self.setNeedsLayout()
  }
}
