import UIKit

/// 대중교통 경로를 탭별로 비교하고 원본 순번을 전달하는 전체 화면 목록이다.
final class TransitRouteListView: UIView {
  /// 버스, 지하철, 혼합 노선을 구분하는 선택기다.
  @IBOutlet private weak var tabs: UISegmentedControl!
  /// 현재 탭에 해당하는 추천 경로 목록이다.
  @IBOutlet private weak var table: UITableView!
  /// 조회 중이거나 해당 수단에 결과가 없을 때 표시한다.
  @IBOutlet private weak var status: UILabel!
  /// 출발과 도착을 표시하는 상단 문구다.
  @IBOutlet private weak var endpoints: UILabel!
  /// 서버가 반환한 순서를 유지하는 후보들이다.
  private var routes: [WalkingRoute] = []
  /// 현재 탭의 각 행에 대응하는 원본 순번이다.
  private var indices: [Int] = []
  /// 지도에 표시된 경로의 원본 순번이다.
  private var selectedIndex: Int?

  /// 사용자가 선택한 경로의 원본 순번을 지도에 알린다.
  var onSelect: ((Int) -> Void)?

  /// 스토리보드에서 연결한 목록의 스타일과 접근성을 설정한다.
  override func awakeFromNib() {
    super.awakeFromNib()
    self.backgroundColor = DirectionsPalette.surface
    self.tintColor = DirectionsPalette.textGreen
    self.accessibilityViewIsModal = true
    self.tabs.selectedSegmentTintColor = DirectionsPalette.buttonGreen
    self.tabs.setTitleTextAttributes([.foregroundColor: UIColor.white], for: .selected)
    self.table.backgroundColor = .clear
    self.table.dataSource = self
    self.table.delegate = self
    self.table.rowHeight = UITableView.automaticDimension
    self.table.estimatedRowHeight = 112
    self.table.register(UITableViewCell.self, forCellReuseIdentifier: "TransitRoute")
  }

  /// 새 지점 조회 시 이전 결과를 비우고 전환 즉시 대기 상태를 표시한다.
  ///
  /// - Parameters:
  ///   - from: 현재 출발지다.
  ///   - to: 현재 도착지다.
  func beginLoading(from: String, to: String) {
    self.endpoints.text = "\(from) → \(to)"
    self.routes = []
    self.indices = []
    self.tabs.isEnabled = false
    self.tabs.selectedSegmentIndex = 0
    self.status.text = "대중교통 경로를 찾고 있어요."
    self.status.isHidden = false
    self.table.reloadData()
    self.isHidden = false
  }

  /// 기존 선택이 있으면 해당 탭으로, 없으면 결과가 있는 첫 탭으로 이동한다.
  ///
  /// - Parameters:
  ///   - routes: 현재 두 지점의 모든 경로다.
  ///   - selectedIndex: 지도에 표시 중인 경로의 원본 순번이다.
  func show(_ routes: [WalkingRoute], selectedIndex: Int?) {
    self.routes = routes
    self.selectedIndex = selectedIndex
    /// 원본 순번으로 찾은 선택 경로의 탭이다.
    let selected = selectedIndex.flatMap {
      routes.indices.contains($0) ? routes[$0].transit?.category : nil
    }
    /// 버스부터 결과가 있는 첫 탭을 확인한다.
    let first = TransitCategory.allCases.first { !$0.indices(in: routes).isEmpty }
    self.tabs.isEnabled = true
    self.tabs.selectedSegmentIndex = (selected ?? first ?? .bus).rawValue
    self.isHidden = false
    self.changeTab()
    UIAccessibility.post(notification: .screenChanged, argument: self.tabs)
  }

  /// 서버 재조회 없이 해당 탭의 후보만 갱신한다.
  @IBAction private func changeTab() {
    guard let category = TransitCategory(rawValue: self.tabs.selectedSegmentIndex) else { return }
    self.indices = category.indices(in: self.routes)
    self.status.text = "\(category.title) 경로가 없어요.\n다른 탭을 선택해 주세요."
    self.status.isHidden = !self.indices.isEmpty
    self.table.reloadData()
    self.table.setContentOffset(.zero, animated: false)
    if let selected = self.selectedIndex, let row = self.indices.firstIndex(of: selected) {
      self.table.scrollToRow(at: IndexPath(row: row, section: 0), at: .middle, animated: false)
    }
  }
}

/// 경로 비교에 필요한 시간, 요금, 노선과 승하차 위치를 표시한다.
extension TransitRouteListView: UITableViewDataSource {
  /// 현재 탭에 해당하는 후보 수를 반환한다.
  ///
  /// - Parameters:
  ///   - tableView: 경로 목록이다.
  ///   - section: 목록의 구역 순번이다.
  /// - Returns: 선택 가능한 행 수다.
  func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
    self.indices.count
  }

  /// 이동 구간과 비용을 요약하고 지도에 표시한 경로에 체크 표시를 붙인다.
  ///
  /// - Parameters:
  ///   - tableView: 경로 후보를 표시하는 목록이다.
  ///   - indexPath: 현재 탭 안에서의 행 위치다.
  /// - Returns: 경로 정보가 담긴 셀이다.
  func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
    /// 재사용할 경로 셀이다.
    let cell = tableView.dequeueReusableCell(withIdentifier: "TransitRoute", for: indexPath)
    /// 모든 후보 중 이 행의 원본 순번이다.
    let index = self.indices[indexPath.row]
    /// 총시간과 거리를 제공하는 후보 경로다.
    let route = self.routes[index]
    guard let transit = route.transit else { return cell }

    /// 환승 도보를 제외한 첫 승차와 마지막 하차 구간이다.
    let rides = transit.steps.filter { $0.kind != .walking }
    /// 도보와 탑승 거리를 합친 전체 거리다.
    let distance = PlaceFormatters.distanceText(meters: route.distanceMeters)
    /// 노선과 승하차 위치를 줄 단위로 구분한다.
    var lines = [transit.lines + " · " + distance]
    if let from = rides.first?.stops.first, let to = rides.last?.stops.last {
      lines.append("\(from) → \(to)")
    }
    /// 전체 소요 시간을 표시한다.
    let duration = PlaceFormatters.durationText(
      seconds: route.expectedTravelTimeSeconds,
      transport: "총"
    )
    /// 시스템 글자 크기에 따라 줄바꿈되는 셀 내용이다.
    var content = cell.defaultContentConfiguration()
    content.text = duration + "  ·  " + transit.costSummary
    content.textProperties.font = .preferredFont(forTextStyle: .headline)
    content.textProperties.color = DirectionsPalette.textGreen
    content.textProperties.numberOfLines = 0
    content.secondaryText = lines.joined(separator: "\n")
    content.secondaryTextProperties.color = .label
    content.secondaryTextProperties.font = .preferredFont(forTextStyle: .subheadline)
    content.secondaryTextProperties.numberOfLines = 0
    content.textToSecondaryTextVerticalPadding = 8
    content.directionalLayoutMargins = .init(top: 18, leading: 20, bottom: 18, trailing: 12)
    cell.contentConfiguration = content
    cell.backgroundColor = .clear
    cell.accessoryType = self.selectedIndex == index ? .checkmark : .disclosureIndicator
    return cell
  }
}

/// 탭에서 선택한 행을 지도에 전달한다.
extension TransitRouteListView: UITableViewDelegate {
  /// 현재 탭의 순번을 전체 후보 순번으로 변환한다.
  ///
  /// - Parameters:
  ///   - tableView: 경로 목록이다.
  ///   - indexPath: 사용자가 누른 행 위치다.
  func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
    tableView.deselectRow(at: indexPath, animated: false)
    guard self.indices.indices.contains(indexPath.row) else { return }
    self.onSelect?(self.indices[indexPath.row])
  }
}
