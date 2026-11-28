import Cocoa
import FlutterMacOS

@main
class AppDelegate: FlutterAppDelegate {
  @IBAction func showAbout(_ sender: Any?) {
    guard
      let window = NSApp.windows.first(where: { $0 is MainFlutterWindow }),
      let flutterViewController = window.contentViewController as? FlutterViewController
    else {
      return
    }
    FlutterMethodChannel(
      name: "com.uiptv.desktop/app_menu",
      binaryMessenger: flutterViewController.engine.binaryMessenger
    ).invokeMethod("showAbout", arguments: nil)
  }

  override func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
    return true
  }

  override func applicationSupportsSecureRestorableState(_ app: NSApplication) -> Bool {
    return true
  }
}
