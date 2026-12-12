import Cocoa
import Foundation
import ImageIO
import os
import sijia_image

/// 加载单帧和 GIF/WebP 动图；图片请求与 iOS 示例使用相同的 response 协议。
final class SJLoadImage: NSObject, SJLoadImageDelegate {
  func request(_ request: SJImageRequest, callback: @escaping SJLoadImageCallback) {
    let url = request.url
    let package = request.flutterPackageName
    DispatchQueue.global(qos: .userInitiated).async {
      let response = Self.loadImage(url: url, package: package)
      DispatchQueue.main.async {
        callback(response)
      }
    }
  }

  func cancel(_ request: SJImageRequest) {
    // 与 iOS 示例一致，只记录释放；插件会忽略已释放请求的晚到结果。
    os_log(
      "[SJLoadImage] cancel requestId=%{public}@ url=%{public}@",
      request.requestId,
      request.url
    )
  }

  private static func loadImage(url: String, package: String?) -> SJImageResponse {
    let data: Data?
    let image: NSImage?
    if url.hasPrefix("http") {
      data = URL(string: url).flatMap { try? Data(contentsOf: $0) }
      image = data.flatMap(NSImage.init(data:))
    } else if let path = SJImagePath.localFilePath(for: url) ?? SJImagePath.bundlePath(for: url, package: package) {
      data = try? Data(contentsOf: URL(fileURLWithPath: path))
      // 单帧沿用 AppKit 的文件 representation 和逻辑尺寸。
      image = NSImage(contentsOfFile: path)
    } else {
      data = nil
      image = nil
    }
    guard let image else {
      return SJImageResponse.failWithError("加载失败, url=\(url)") as! SJImageResponse
    }
    if let data, let response = animatedResponse(data: data, size: image.size) {
      return response
    }
    return SJImageResponse.success(with: image) as! SJImageResponse
  }

  /// 逐帧创建独立的 NSImage，避免纹理只反复绘制 NSImage 的首帧。
  private static func animatedResponse(data: Data, size: NSSize) -> SJImageResponse? {
    guard let source = CGImageSourceCreateWithData(data as CFData, nil),
          CGImageSourceGetCount(source) > 1,
          let properties = CGImageSourceCopyProperties(source, nil) as? [String: Any] else {
      return nil
    }
    let dictionaryKey: String
    let loopKey: String
    let delayKey: String
    let unclampedDelayKey: String
    if properties[kCGImagePropertyGIFDictionary as String] != nil {
      dictionaryKey = kCGImagePropertyGIFDictionary as String
      loopKey = kCGImagePropertyGIFLoopCount as String
      delayKey = kCGImagePropertyGIFDelayTime as String
      unclampedDelayKey = kCGImagePropertyGIFUnclampedDelayTime as String
    } else if properties[kCGImagePropertyWebPDictionary as String] != nil {
      dictionaryKey = kCGImagePropertyWebPDictionary as String
      loopKey = kCGImagePropertyWebPLoopCount as String
      delayKey = kCGImagePropertyWebPDelayTime as String
      unclampedDelayKey = kCGImagePropertyWebPUnclampedDelayTime as String
    } else {
      return nil
    }
    let animation = properties[dictionaryKey] as? [String: Any]
    let loopCount = (animation?[loopKey] as? NSNumber)?.uintValue ?? 0
    var frames: [SJImageFrame] = []
    for index in 0..<CGImageSourceGetCount(source) {
      guard let frame = CGImageSourceCreateImageAtIndex(source, index, nil) else {
        return nil
      }
      let frameProperties = CGImageSourceCopyPropertiesAtIndex(source, index, nil) as? [String: Any]
      let timing = frameProperties?[dictionaryKey] as? [String: Any]
      var duration = (timing?[unclampedDelayKey] as? NSNumber)?.doubleValue
        ?? (timing?[delayKey] as? NSNumber)?.doubleValue ?? 0.1
      if !duration.isFinite || duration < 0.011 {
        duration = 0.1
      }
      frames.append(SJImageFrame(image: NSImage(cgImage: frame, size: size), duration: duration))
    }
    return SJImageResponse.success(withMultiFrameImage: frames, loopCount: loopCount) as? SJImageResponse
  }
}
