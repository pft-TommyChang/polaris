import Cocoa
import FlutterMacOS

class MainFlutterWindow: NSWindow {
  override func awakeFromNib() {
    let flutterViewController = FlutterViewController()
    let windowFrame = self.frame
    self.contentViewController = flutterViewController
    self.setFrame(windowFrame, display: true)

    RegisterGeneratedPlugins(registry: flutterViewController)

    super.awakeFromNib()

    // Keep the native title bar and traffic lights like the Sirius dashboard.
    setContentSize(NSSize(width: 690, height: 374))
    contentMinSize = NSSize(width: 420, height: 285)
    center()
  }
}
