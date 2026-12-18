import Foundation
import sijia_image

/// 把图片解析成本地文件路径，对应 iOS 的 SJGetImageLocalPath。
final class SJGetImageLocalPath: NSObject, SJGetImageLocalPathDelegate {
  func request(_ request: SJImageRequest, callback: @escaping GetImageLocalPathCallback) {
    let url = request.url
    if url.isEmpty {
      callback(nil)
      return
    }
    if url.hasPrefix("http") {
      download(url: url, callback: callback)
      return
    }
    let path = SJImagePath.localFilePath(for: url) ?? SJImagePath.bundlePath(for: url, package: request.flutterPackageName)
    callback(path)
  }

  private func download(url: String, callback: @escaping GetImageLocalPathCallback) {
    DispatchQueue.global(qos: .userInitiated).async {
      guard let remote = URL(string: url), let data = try? Data(contentsOf: remote) else {
        DispatchQueue.main.async {
          callback(nil)
        }
        return
      }
      let directory = FileManager.default.temporaryDirectory.appendingPathComponent("sijia_image", isDirectory: true)
      try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
      let file = directory.appendingPathComponent(Self.fileName(for: url))
      do {
        try data.write(to: file, options: .atomic)
        DispatchQueue.main.async {
          callback(file.path)
        }
      } catch {
        DispatchQueue.main.async {
          callback(nil)
        }
      }
    }
  }

  private static func fileName(for url: String) -> String {
    let allowed = CharacterSet.alphanumerics
    let name = url.unicodeScalars.map { allowed.contains($0) ? String($0) : "_" }.joined()
    let suffix = name.suffix(80)
    return suffix.isEmpty ? "image" : String(suffix)
  }
}
