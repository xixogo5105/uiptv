import Cocoa
import FlutterMacOS

class MainFlutterWindow: NSWindow {
  override func awakeFromNib() {
    // The nib's default-sized window is visible as soon as it is loaded. Hide
    // it before attaching Flutter so that size is never shown during startup.
    self.orderOut(nil)

    let flutterViewController = FlutterViewController()
    let windowFrame = self.frame
    self.contentViewController = flutterViewController
    self.setFrame(windowFrame, display: false)

    RegisterGeneratedPlugins(registry: flutterViewController)

    super.awakeFromNib()

    // Keep the window hidden while AppKit applies its initial window state.
    self.orderOut(nil)

    // Zoom while hidden so the first visible frame is already maximized.
    let windowCenter = NSPoint(x: self.frame.midX, y: self.frame.midY)
    let targetScreen = NSScreen.screens.first(where: {
      $0.frame.contains(windowCenter)
    }) ?? NSScreen.main
    if !self.isZoomed {
      self.zoom(nil)
    }
    if let targetScreen {
      self.setFrame(targetScreen.visibleFrame, display: false)
    }
    self.orderOut(nil)
  }
}
