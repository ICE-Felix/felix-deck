import Cocoa
import FlutterMacOS
import icefelix_window_manager

class MainFlutterWindow: NSWindow {
  override func awakeFromNib() {
    let flutterViewController = FlutterViewController()
    // Start at the player's size and without a system title bar, so the
    // default 800x600 window never flashes on screen.
    self.styleMask.remove(.titled)
    var windowFrame = self.frame
    windowFrame.size = NSSize(width: 400, height: 164)
    self.contentViewController = flutterViewController
    self.setFrame(windowFrame, display: true)

    RegisterGeneratedPlugins(registry: flutterViewController)

    // The equalizer and playlist are separate windows, each with its own
    // Flutter engine; give them the app's plugins (the file picker) too.
    IcefelixWindowManagerPlugin.onWindowCreated = { controller in
      RegisterGeneratedPlugins(registry: controller)
    }

    super.awakeFromNib()
  }
}
