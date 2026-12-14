import UIKit

/// 장소 상세 (S1-4). 장소 정보와 미니 지도를 보여주고 길찾기를 시작한다.
final class PlaceDetailViewController: UIViewController {
  private static let missingText = "정보 없음"

  // MARK: Outlets

  @IBOutlet private weak var scrollView: UIScrollView!
  @IBOutlet private weak var backButton: UIButton!
  @IBOutlet private weak var titleLabel: UILabel!
  @IBOutlet private weak var ratingCategoryLabel: UILabel!
  @IBOutlet private weak var summaryLabel: UILabel!
  @IBOutlet private weak var addressLabel: UILabel!
  @IBOutlet private weak var hoursLabel: UILabel!
  @IBOutlet private weak var priceLabel: UILabel!
  @IBOutlet private weak var distanceLabel: UILabel!
  @IBOutlet private weak var miniMapImageView: UIImageView!
  @IBOutlet private weak var miniMapMessageLabel: UILabel!
  @IBOutlet private weak var miniMapSpinner: UIActivityIndicatorView!
  @IBOutlet private weak var routeButton: UIButton!
  @IBOutlet private weak var routeActivityIndicator: UIActivityIndicatorView!

  // MARK: Dependencies

  var place: Place!
  var staticMapService: StaticMapService!
  var onBack: (() -> Void)?
  var onRouteRequested: (() -> Void)?

  // MARK: State

  private var miniMapTask: Task<Void, Never>?
  private var hasRequestedMiniMap = false

  deinit {
    self.miniMapTask?.cancel()
  }

  // MARK: Lifecycle

  override func viewDidLoad() {
    super.viewDidLoad()
    self.scrollView.contentInsetAdjustmentBehavior = .never
    self.backButton.setImage(UIImage(systemName: "chevron.left"), for: .normal)
    self.backButton.tintColor = .label
    self.routeActivityIndicator.color = .white
    self.routeActivityIndicator.stopAnimating()
    self.miniMapSpinner.stopAnimating()
    self.miniMapMessageLabel.isHidden = true
    self.configureContent()
  }

  override func viewWillAppear(_ animated: Bool) {
    super.viewWillAppear(animated)
    self.navigationController?.setNavigationBarHidden(true, animated: animated)
  }

  override func viewDidLayoutSubviews() {
    super.viewDidLayoutSubviews()
    // 미니 지도 영역의 폭이 정해진 뒤 한 번만 이미지를 요청한다.
    guard !self.hasRequestedMiniMap, self.miniMapImageView.bounds.width > 0 else {
      return
    }
    self.hasRequestedMiniMap = true
    self.loadMiniMap()
  }

  // MARK: Actions

  @IBAction private func backButtonDidTap(_ sender: UIButton) {
    self.onBack?()
  }

  @IBAction private func routeButtonDidTap(_ sender: UIButton) {
    self.onRouteRequested?()
  }

  // MARK: Public

  /// 현재 위치를 확인하는 동안 길찾기 버튼을 잠근다.
  func setRouteRequesting(_ isRequesting: Bool) {
    self.routeButton.isEnabled = !isRequesting
    self.routeButton.alpha = isRequesting ? 0.6 : 1
    if isRequesting {
      self.routeActivityIndicator.startAnimating()
    } else {
      self.routeActivityIndicator.stopAnimating()
    }
  }

  // MARK: Private

  private func configureContent() {
    let missing = Self.missingText
    let details = self.place.details

    self.titleLabel.text = self.place.name
    self.ratingCategoryLabel.text = [Self.ratingText(from: details), self.place.category]
      .joined(separator: " · ")
    self.summaryLabel.text = details?.summary ?? missing
    self.addressLabel.text = details?.address ?? missing
    self.hoursLabel.text = details?.openingHoursText ?? missing
    self.priceLabel.text = details?.priceKRWPerPerson.map { Self.priceText($0) } ?? missing
    self.distanceLabel.text = self.place.distanceMeters.map {
      "검색 기준점에서 \(PlaceFormatters.distanceText(meters: $0)) (직선거리)"
    } ?? missing

    self.titleLabel.accessibilityTraits = .header
  }

  private static func ratingText(from details: PlaceDetails?) -> String {
    guard let rating = details?.rating else {
      return "★ \(Self.missingText)"
    }
    var text = String(format: "★ %.1f", rating)
    if let count = details?.reviewCount {
      text += " (\(count.formatted()))"
    }
    return text
  }

  private static func priceText(_ won: Int) -> String {
    return "1인 \(won.formatted())원"
  }

  private func loadMiniMap() {
    self.miniMapSpinner.startAnimating()
    let size = self.miniMapImageView.bounds.size
    let scale = Int(self.traitCollection.displayScale.rounded())
    let center = self.place.coordinate

    self.miniMapTask = Task { [weak self] in
      guard let self = self else {
        return
      }
      do {
        let data = try await self.staticMapService.mapImageData(
          center: center,
          size: size,
          scale: scale
        )
        guard !Task.isCancelled else {
          return
        }
        self.miniMapSpinner.stopAnimating()
        if let image = UIImage(data: data) {
          self.miniMapImageView.image = image
        } else {
          self.showMiniMapMessage("지도를 표시할 수 없어요")
        }
      } catch is CancellationError {
        return
      } catch {
        self.miniMapSpinner.stopAnimating()
        self.showMiniMapMessage(
          (error as? ServiceError)?.userMessage ?? "지도를 불러오지 못했어요"
        )
      }
    }
  }

  private func showMiniMapMessage(_ message: String) {
    self.miniMapSpinner.stopAnimating()
    self.miniMapMessageLabel.text = message
    self.miniMapMessageLabel.isHidden = false
  }
}
