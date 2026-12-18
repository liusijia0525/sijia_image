import Cocoa
import FlutterMacOS
import sijia_image

@main
class AppDelegate: FlutterAppDelegate {
  override func applicationDidFinishLaunching(_ notification: Notification) {
    SJImage.registerLoad(SJLoadImage())
    SJImage.registerGet(SJGetImageLocalPath())
  }

  override func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
    return true
  }

  override func applicationSupportsSecureRestorableState(_ app: NSApplication) -> Bool {
    return true
  }
}
