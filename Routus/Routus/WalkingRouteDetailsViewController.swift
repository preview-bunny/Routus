import UIKit

/// 지도에 표시한 도보 경로를 출발지부터 순서대로 보여주는 하단 시트다.
final class WalkingRouteDetailsViewController: UIViewController {
  /// 총거리와 예상 도보 시간을 표시한다.
  @IBOutlet private weak var summaryLabel: UILabel!
  /// 이동 순서대로 구간과 안내 문구를 표시한다.
  @IBOutlet private weak var tableView: UITableView!
  /// 시트를 닫고 기존 길안내를 시작한다.
  @IBOutlet private weak var startButton: UIButton!

  /// 시트를 열기 전에 전달받은 경로 정보다.
  var details: WalkingRouteDetails!
  /// 시트가 닫힌 뒤 실행할 안내 시작 동작이다.
  var onStart: (() -> Void)?

  /// 요약과 목록을 설정하고 안내 시작 가능 여부를 반영한다.
  override func viewDidLoad() {
    super.viewDidLoad()
    self.view.backgroundColor = DirectionsPalette.surface
    self.summaryLabel.text = self.details.summary
    self.summaryLabel.textColor = DirectionsPalette.textGreen
    self.tableView.backgroundColor = .clear
    self.tableView.register(UITableViewCell.self, forCellReuseIdentifier: "Step")
    self.tableView.rowHeight = UITableView.automaticDimension
    self.tableView.estimatedRowHeight = 64
    self.tableView.dataSource = self
    self.startButton.configuration?.baseBackgroundColor = DirectionsPalette.buttonGreen
    self.startButton.isEnabled = self.onStart != nil
  }

  /// 지도의 표시 범위와 경로를 그대로 두고 시트만 닫는다.
  @IBAction private func closeDetails() {
    self.dismiss(animated: true)
  }

  /// 시트가 사라진 뒤 길찾기 화면과 동일한 절차로 현재 위치를 다시 확인한다.
  @IBAction private func startGuidance() {
    guard let onStart = self.onStart else { return }
    self.startButton.isEnabled = false
    self.dismiss(animated: false, completion: onStart)
  }
}

/// 도보 경로의 시작점, 구간별 동작과 도착지를 목록으로 구성한다.
extension WalkingRouteDetailsViewController: UITableViewDataSource {
  /// 구간 안내가 없을 때도 두 끝점을 표시한다.
  ///
  /// - Parameters:
  ///   - tableView: 경로 상세 목록이다.
  ///   - section: 목록의 구역 번호다.
  /// - Returns: 출발지와 도착지를 포함한 전체 행 수다.
  func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
    return max(2, self.details.steps.count + 1)
  }

  /// 각 구간에 거리, 진행 방향과 제공자가 알려 준 세부 내용을 표시한다.
  ///
  /// - Parameters:
  ///   - tableView: 행을 재사용할 목록이다.
  ///   - indexPath: 이동 순서에 해당하는 행의 위치다.
  /// - Returns: 해당 구간의 설명과 아이콘을 담은 셀이다.
  func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
    /// 출발지부터 순서대로 표시할 행이다.
    let cell = tableView.dequeueReusableCell(withIdentifier: "Step", for: indexPath)
    /// 긴 지명과 보행 안내를 여러 줄로 표시하는 기본 목록 형식이다.
    var content = cell.defaultContentConfiguration()
    content.textProperties.font = .preferredFont(forTextStyle: .headline)
    content.textProperties.numberOfLines = 0
    content.secondaryTextProperties.numberOfLines = 0
    content.secondaryTextProperties.color = .secondaryLabel
    content.imageProperties.tintColor = DirectionsPalette.textGreen
    content.imageProperties.reservedLayoutSize = CGSize(width: 28, height: 28)
    content.directionalLayoutMargins = .init(top: 14, leading: 20, bottom: 14, trailing: 20)

    if indexPath.row == 0 {
      content.text = "출발"
      content.secondaryText = self.details.origin
      content.image = UIImage(systemName: "location.circle.fill")
    } else if self.details.steps.isEmpty {
      content.text = "도착"
      content.secondaryText = self.details.destination
      content.image = UIImage(systemName: "flag.checkered")
    } else {
      /// 첫 행은 출발지이므로 구간 번호는 행 번호보다 하나 작다.
      let step = self.details.steps[indexPath.row - 1]
      content.text = step.title
      content.image = UIImage(systemName: step.direction.symbolName)
      if step.direction == .destination {
        content.secondaryText = self.details.destination
      } else if step.detail != step.title && step.detail != step.direction.rawValue {
        content.secondaryText = step.detail
      }
    }
    cell.backgroundColor = .clear
    cell.contentConfiguration = content
    return cell
  }
}

/// 실시간 안내와 상세 목록에서 같은 방향 아이콘을 사용한다.
extension WalkingInstruction.Direction {
  /// 이동 방향을 나타내는 시스템 이미지 이름이다.
  var symbolName: String {
    switch self {
    case .left: return "arrow.turn.up.left"
    case .right: return "arrow.turn.up.right"
    case .reverse: return "arrow.uturn.down"
    case .straight: return "arrow.up"
    case .destination: return "flag.checkered"
    }
  }
}
