import UIKit

/// 장소 사진과 사진을 받기 전 표시할 번들 이미지를 불러온다.
@MainActor
enum PlacePhoto {
  /// 사진이 없거나 로딩 중일 때 표시할 이미지다.
  static var placeholder: UIImage? { UIImage(systemName: "photo") }

  /// 등록된 샘플 사진이나 장소 유형별 임시 사진을 고른다.
  ///
  /// - Parameters:
  ///   - category: 장소의 원래 카테고리다.
  ///   - url: 장소 데이터에 포함된 사진 주소다.
  ///   - defaultAsset: 카테고리를 알 수 없을 때 표시할 기존 에셋 이름이다.
  /// - Returns: 앱에 포함된 임시 사진이며 에셋을 읽을 수 없으면 기본 아이콘이다.
  static func bundled(
    category: String,
    url: URL?,
    defaultAsset: String = "PlaceDetailRest"
  ) -> UIImage? {
    if let url, url.scheme == "routus-sample", let name = url.host,
      let image = UIImage(named: "RoutusPhoto_\(name)") {
      return image
    }
    if let group = PlaceCategoryGroup(category: category),
      let image = UIImage(named: "RoutusPhoto_\(group.rawValue)") {
      return image
    }
    return UIImage(named: defaultAsset) ?? self.placeholder
  }

  /// 샘플 에셋이나 원격 주소에서 장소 사진을 불러온다.
  ///
  /// - Parameter url: 장소 사진을 가리키는 주소.
  /// - Returns: 읽어 온 이미지. 주소가 유효하지 않거나 읽기에 실패하면 nil.
  static func load(_ url: URL) async -> UIImage? {
    if url.scheme == "routus-sample", let name = url.host {
      return UIImage(named: "RoutusPhoto_\(name)")
    }
    guard
      url.scheme == "https" || url.scheme == "http"
    else {
      return nil
    }
    guard
      let (data, response) = try? await URLSession.shared.data(from: url),
      let response = response as? HTTPURLResponse,
      (200..<300).contains(response.statusCode),
      !Task.isCancelled
    else {
      return nil
    }

    return UIImage(data: data)
  }
}
