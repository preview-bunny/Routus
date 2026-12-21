import UIKit

/// 일반 상세와 추천 상세에서 대표 사진과 사진 위 상태 안내를 함께 관리한다.
final class PlaceDetailPhotoView: UIImageView {
  /// 사진을 가져오지 못했을 때만 재시도를 받는 안내 버튼이다.
  @IBOutlet private weak var statusButton: UIButton!

  /// 현재 장소의 원격 사진 주소다. 번들 사진은 별도로 요청하지 않는다.
  private var remoteURL: URL?
  /// 화면 읽기에서 사진의 대상을 설명할 장소명이다.
  private var placeName = ""
  /// 장소가 바뀌거나 상세 화면이 닫히면 취소할 다운로드다.
  private var photoTask: Task<Void, Never>?

  /// 대체 이미지를 즉시 표시하고 유효한 원격 주소가 있을 때만 사진을 요청한다.
  ///
  /// - Parameters:
  ///   - name: 장소의 표시 이름이다.
  ///   - category: 대체 사진을 선택하는 장소 분류다.
  ///   - url: 서버의 사진 주소 또는 앱에 포함된 샘플 주소다.
  ///   - defaultAsset: 분류에 맞는 사진이 없을 때 사용할 이미지 이름이다.
  func configure(
    name: String,
    category: String,
    url: URL?,
    defaultAsset: String = "PlaceDetailRest"
  ) {
    self.cancelLoading()
    self.placeName = name
    self.image = PlacePhoto.bundled(category: category, url: url, defaultAsset: defaultAsset)
    self.statusButton.isHidden = true
    self.isAccessibilityElement = false
    self.accessibilityLabel = nil
    self.remoteURL = nil

    guard
      let url,
      let scheme = url.scheme?.lowercased(),
      ["http", "https"].contains(scheme),
      url.host?.isEmpty == false
    else {
      return
    }

    self.remoteURL = url
    self.loadPhoto()
  }

  /// 상세가 닫히거나 새 장소로 바뀌면 이전 응답을 무시한다.
  func cancelLoading() {
    self.photoTask?.cancel()
    self.photoTask = nil
  }

  /// 처음 조회하거나 사용자가 다시 시도할 때 현재 장소의 사진만 불러온다.
  @IBAction private func loadPhoto() {
    guard let url = self.remoteURL, self.photoTask == nil else { return }

    self.showStatus("사진 불러오는 중", loading: true)
    self.photoTask = Task { [weak self] in
      /// 다운로드 또는 이미지 변환에 실패한 경우 nil이다.
      let photo = await PlacePhoto.load(url)

      guard let self, !Task.isCancelled else { return }

      self.photoTask = nil
      guard
        let photo
      else {
        self.showStatus("사진 다시 불러오기", retry: true)
        return
      }

      self.statusButton.isHidden = true
      self.image = photo
      self.isAccessibilityElement = true
      self.accessibilityLabel = "\(self.placeName) 대표 사진"
    }
  }

  /// 사진 상태에 맞춰 안내 문구와 재시도 동작을 설정한다.
  ///
  /// - Parameters:
  ///   - title: 사진 위에 표시할 짧은 문구다.
  ///   - loading: 다운로드 중 진행 표시를 보여 줄지 나타낸다.
  ///   - retry: 사용자가 실패한 요청을 다시 보낼 수 있는지 나타낸다.
  private func showStatus(_ title: String, loading: Bool = false, retry: Bool = false) {
    /// 사진 밝기와 관계없이 문구를 읽을 수 있도록 어두운 배경을 사용한다.
    var configuration = UIButton.Configuration.filled()
    configuration.cornerStyle = .capsule
    configuration.baseBackgroundColor = UIColor.black.withAlphaComponent(0.7)
    configuration.baseForegroundColor = .white
    configuration.title = title
    configuration.titleTextAttributesTransformer = .init { base in
      /// 사진 안내에 사용할 글꼴을 적용한다.
      var attributes = base
      attributes.font = AppFont.preferred(.footnote)
      return attributes
    }
    configuration.image = retry ? UIImage(systemName: "arrow.clockwise") : nil
    configuration.showsActivityIndicator = loading
    configuration.imagePadding = 6
    self.statusButton.configuration = configuration
    self.statusButton.isHidden = false
    self.statusButton.isUserInteractionEnabled = retry
    self.statusButton.isAccessibilityElement = retry
    self.isAccessibilityElement = loading
    self.accessibilityLabel = loading ? "\(self.placeName) 사진 불러오는 중" : nil
  }
}
