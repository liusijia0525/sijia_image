import Foundation
import FlutterMacOS

/// 把图片 URL 解析成 macOS 上的本地路径。
enum SJImagePath {
  static func localFilePath(for url: String) -> String? {
    guard url.hasPrefix("file://") else {
      return nil
    }
    guard let parsed = URL(string: url), parsed.isFileURL else {
      return nil
    }
    let path = parsed.path
    return FileManager.default.fileExists(atPath: path) ? path : nil
  }

  static func bundlePath(for url: String, package: String?) -> String? {
    let key: String
    if url.hasPrefix("asset://") {
      var name = String(url.dropFirst("asset://".count))
      if name.hasPrefix("/") {
        name.removeFirst()
      }
      key = name
    } else if let package, !package.isEmpty {
      key = FlutterDartProject.lookupKey(forAsset: url, fromPackage: package)
    } else {
      key = FlutterDartProject.lookupKey(forAsset: url)
    }
    return bundleFilePath(forKey: key)
  }

  /// macOS 的 lookupKey 是相对 .app 根目录的路径。
  private static func bundleFilePath(forKey key: String) -> String? {
    let bases = [Bundle.main.resourceURL, Bundle.main.bundleURL].compactMap { $0 }
    for base in bases {
      var fileURL = base
      for part in key.split(separator: "/") where !part.isEmpty {
        fileURL.appendPathComponent(String(part))
      }
      if FileManager.default.fileExists(atPath: fileURL.path) {
        return fileURL.path
      }
      let flutterURL = base.appendingPathComponent("flutter_assets", isDirectory: true)
        .appendingPathComponent(key)
      if FileManager.default.fileExists(atPath: flutterURL.path) {
        return flutterURL.path
      }
    }
    return nil
  }
}
