import Cocoa
import FlutterMacOS

@main
class AppDelegate: FlutterAppDelegate {
  private var isTerminationRequestPending = false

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

  override func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
    if isTerminationRequestPending {
      return .terminateLater
    }

    guard
      let window = NSApp.windows.first(where: { $0 is MainFlutterWindow }),
      let flutterViewController = window.contentViewController as? FlutterViewController
    else {
      return .terminateNow
    }

    isTerminationRequestPending = true
    let channel = FlutterMethodChannel(
      name: "com.uiptv.desktop/app_menu",
      binaryMessenger: flutterViewController.engine.binaryMessenger
    )
    channel.invokeMethod("prepareForTermination", arguments: nil) { [weak self] _ in
      DispatchQueue.main.async {
        self?.isTerminationRequestPending = false
        NSApp.reply(toApplicationShouldTerminate: true)
      }
    }
    return .terminateLater
  }

  override func applicationSupportsSecureRestorableState(_ app: NSApplication) -> Bool {
    return true
  }
}
