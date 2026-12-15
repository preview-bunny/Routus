import UIKit

/// 추천 및 즐겨찾기의 장소 사진을 불러온다.
@MainActor
enum PlacePhoto {
  /// 사진이 없거나 로딩 중일 때 표시할 이미지다.
  static var placeholder: UIImage? { UIImage(systemName: "photo") }

  /// 샘플 에셋이나 원격 주소에서 장소 사진을 불러온다.
  ///
  /// - Parameter url: 장소 사진을 가리키는 주소.
  /// - Returns: 읽어 온 이미지. 주소가 유효하지 않거나 읽기에 실패하면 nil.
  static func load(_ url: URL) async -> UIImage? {
    if url.scheme == "routus-sample", let name = url.host {
      return UIImage(named: "RoutusPhoto_\(name)")
    }
    guard url.scheme == "https" || url.scheme == "http" else { return nil }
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
