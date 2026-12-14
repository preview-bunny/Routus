import UIKit

@MainActor
enum PlacePhoto {
  static var placeholder: UIImage? { UIImage(systemName: "photo") }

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
