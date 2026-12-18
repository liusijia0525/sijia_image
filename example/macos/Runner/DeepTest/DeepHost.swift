import AppKit
import FlutterMacOS
import Foundation

final class MacDeepHost {
  private static var current: MacDeepHost?

  private let channel: FlutterMethodChannel
  private let sessionId = UUID().uuidString
  private let directory: URL
  private var eventCount = 0
  private var reportCount = 0

  static func configure(messenger: FlutterBinaryMessenger) {
    current = MacDeepHost(messenger: messenger)
  }

  private init(messenger: FlutterBinaryMessenger) {
    let root = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
    directory = root.appendingPathComponent("sijia-image-deep", isDirectory: true)
      .appendingPathComponent(sessionId, isDirectory: true)
    try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    channel = FlutterMethodChannel(name: "sj_deep_test/host", binaryMessenger: messenger)
    channel.setMethodCallHandler { [weak self] call, result in
      self?.handle(call: call, result: result)
    }
    event(name: "session", fields: ["directory": directory.path])
  }

  private func snapshot() -> [String: Any] {
    [
      "package": "sijia_image",
      "platform": "macOS",
      "sessionId": sessionId,
      "eventCount": eventCount,
      "reportCount": reportCount,
      "directory": directory.path,
    ]
  }

  private func handle(call: FlutterMethodCall, result: @escaping FlutterResult) {
    switch call.method {
    case "bootstrap":
      let files = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!.path
      result([
        "package": "sijia_image",
        "platform": "macOS",
        "sessionId": sessionId,
        "engineId": "root",
        "isChild": false,
        "filesDir": files,
        "reportDirectory": directory.path,
        "httpBaseUrl": "http://127.0.0.1",
      ])
    case "recordEvent":
      if let fields = call.arguments as? [String: Any] {
        writeJSON(fields, name: "events.jsonl", append: true)
      }
      result(nil)
    case "snapshot", "collect":
      result(snapshot())
    case "finish":
      reportCount += 1
      let path = writeJSON(call.arguments as? [String: Any] ?? [:], name: "report-\(reportCount).json", append: false)
      event(name: "report", fields: ["path": path])
      result(["reportPath": path])
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  private func event(name: String, fields: [String: Any]) {
    eventCount += 1
    var value: [String: Any] = [
      "package": "sijia_image",
      "platform": "macOS",
      "sessionId": sessionId,
      "event": name,
      "sequence": eventCount,
      "time": Int(Date().timeIntervalSince1970 * 1000),
    ]
    fields.forEach { value[$0.key] = $0.value }
    _ = writeJSON(value, name: "native-events.jsonl", append: true)
    NSLog("[SJDeepHost] %@", String(describing: value))
  }

  @discardableResult
  private func writeJSON(_ value: [String: Any], name: String, append: Bool) -> String {
    let url = directory.appendingPathComponent(name)
    guard JSONSerialization.isValidJSONObject(value), let data = try? JSONSerialization.data(withJSONObject: value) else {
      return url.path
    }
    var line = data
    line.append(0x0A)
    if append, let handle = try? FileHandle(forWritingTo: url) {
      handle.seekToEndOfFile()
      handle.write(line)
      try? handle.close()
    } else {
      try? line.write(to: url, options: .atomic)
    }
    return url.path
  }
}
