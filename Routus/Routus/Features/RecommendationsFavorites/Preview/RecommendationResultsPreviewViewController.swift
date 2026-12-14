import UIKit

/// 지도 위에 추천 결과를 페이지 단위로 표시한다.
final class RecommendationResultsPreviewViewController: UIViewController {
  /// 현재 페이지의 추천 장소를 표시한다.
  @IBOutlet private weak var tableView: UITableView!
  /// 다음 추천 묶음으로 이동한다.
  @IBOutlet private weak var moreButton: UIButton!

  /// 현재 검색에서 받은 전체 추천 결과다.
  var places: [Place] = []
  /// 선택한 결과를 추천 상세로 전달한다.
  var onSelectPlace: ((Place) -> Void)?
  /// 목록에서 장소를 저장하거나 취소할 때 사용하는 저장소다.
  var store: FavoritesEditingStore!
  /// 현재 즐겨찾기에 저장된 장소 식별자다.
  private var savedIDs: Set<String> = []
  /// 현재 페이지의 첫 번째 장소 인덱스다.
  private var pageStart = 0
  /// 한 페이지에 표시하는 최대 장소 수다.
  private let pageSize = 3

  /// 현재 페이지에서 볼 수 있는 추천 장소들이다.
  private var visiblePlaces: [Place] {
    Array(self.places.dropFirst(self.pageStart).prefix(self.pageSize))
  }

  /// 목록과 닫기 및 다른 추천 보기 버튼을 구성한다.
  override func viewDidLoad() {
    super.viewDidLoad()
    self.navigationItem.title = "AI 추천 결과"
    self.view.backgroundColor = .routusCanvas
    self.tableView.backgroundColor = .clear
    self.navigationItem.rightBarButtonItem = UIBarButtonItem(
      systemItem: .close,
      primaryAction: UIAction { [weak self] _ in self?.close() }
    )
    self.tableView.dataSource = self
    self.tableView.delegate = self
    /// 다른 추천 보기 버튼의 글래스 스타일 설정이다.
    var more = UIButton.Configuration.glass()
    more.title = "다른 추천 보기"
    more.image = UIImage(systemName: "arrow.clockwise")
    more.imagePadding = 7
    more.baseForegroundColor = .routusTint
    self.moreButton.configuration = more
    self.moreButton.isEnabled = self.places.count > self.pageSize
  }

  /// 즐겨찾기 저장 상태를 다시 읽어 목록의 하트를 갱신한다.
  ///
  /// - Parameter animated: 화면 전환에 애니메이션을 적용할지 여부.
  override func viewWillAppear(_ animated: Bool) {
    super.viewWillAppear(animated)
    do {
      self.savedIDs = Set(try self.store.loadFavorites().map { $0.place.id })
      self.tableView.reloadData()
    } catch {
      self.showRoutusMessage("즐겨찾기를 불러오지 못했어요")
    }
  }

  /// 다음 추천 묶음을 표시하고 마지막 묶음 뒤에는 처음으로 돌아간다.
  ///
  /// - Parameter sender: 사용자 입력이 발생한 컨트롤.
  @IBAction private func moreButtonDidTap(_ sender: UIButton) {
    guard self.places.count > self.pageSize else { return }
    /// 다음 페이지의 첫 번째 후보 인덱스다.
    let nextStart = self.pageStart + self.pageSize
    self.pageStart = nextStart < self.places.count ? nextStart : 0
    self.tableView.reloadData()
    self.tableView.setContentOffset(.zero, animated: false)
  }

  /// 추천 결과 시트를 닫는다.
  private func close() {
    self.dismiss(animated: true)
  }
}

// MARK: - UITableViewDataSource

/// 현재 페이지의 추천 결과를 테이블에 제공한다.
extension RecommendationResultsPreviewViewController: UITableViewDataSource {
  /// 현재 페이지의 추천 장소 수를 구한다.
  ///
  /// - Parameters:
  ///   - tableView: 장소 목록을 표시하는 테이블 뷰.
  ///   - section: 항목 수를 조회할 섹션 번호.
  /// - Returns: 표시할 행 수.
  func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
    self.visiblePlaces.count
  }

  /// 추천 정보와 하트 동작을 해당 행에 연결한다.
  ///
  /// - Parameters:
  ///   - tableView: 장소 목록을 표시하는 테이블 뷰.
  ///   - indexPath: 대상 항목의 섹션과 위치.
  /// - Returns: 요청한 위치의 장소를 표시할 셀.
  func tableView(
    _ tableView: UITableView,
    cellForRowAt indexPath: IndexPath
  ) -> UITableViewCell {
    /// 추천 장소를 표시할 재사용 셀이다.
    let cell = tableView.dequeueReusableCell(
      withIdentifier: "RecommendationPreviewCell",
      for: indexPath
    )
    if let cell = cell as? RecommendationPreviewCell {
      /// 현재 결과 행에 대응하는 장소다.
      let place = self.visiblePlaces[indexPath.row]
      cell.configure(with: place)
      cell.displayFavorite(self.savedIDs.contains(place.id))
      cell.onToggleFavorite = { [weak self, weak cell] in
        guard let self else { return }
        do {
          /// 하트 동작 이후의 저장 여부다.
          let saved = try self.store.toggleFavorite(place)
          if saved {
            self.savedIDs.insert(place.id)
          } else {
            self.savedIDs.remove(place.id)
          }
          cell?.displayFavorite(saved)
        } catch {
          self.showRoutusMessage("즐겨찾기를 변경하지 못했어요")
        }
      }
    }
    return cell
  }
}

// MARK: - UITableViewDelegate

/// 추천 행 선택을 상세 화면 진입에 연결한다.
extension RecommendationResultsPreviewViewController: UITableViewDelegate {
  /// 사용자가 선택한 결과를 상세 화면에 전달한다.
  ///
  /// - Parameters:
  ///   - tableView: 장소 목록을 표시하는 테이블 뷰.
  ///   - indexPath: 대상 항목의 섹션과 위치.
  func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
    tableView.deselectRow(at: indexPath, animated: true)
    /// 선택한 행에 대응하는 추천 장소다.
    let place = self.visiblePlaces[indexPath.row]
    self.onSelectPlace?(place)
  }
}
