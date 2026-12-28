import Cocoa
import FlutterMacOS

class MainFlutterWindow: NSWindow {
  override func awakeFromNib() {
    let flutterViewController = FlutterViewController()
    let windowFrame = self.frame
    self.contentViewController = flutterViewController
    self.setFrame(windowFrame, display: true)

    RegisterGeneratedPlugins(registry: flutterViewController)

    // Settings → Theme also restyles the native title bar, like Sirius.
    // "system" clears the override so the window follows macOS again.
    FlutterMethodChannel(
      name: "polaris/window",
      binaryMessenger: flutterViewController.engine.binaryMessenger
    ).setMethodCallHandler { call, result in
      guard call.method == "setAppearance" else {
        result(FlutterMethodNotImplemented)
        return
      }
      let appearance: NSAppearance?
      switch call.arguments as? String {
      case "light": appearance = NSAppearance(named: .aqua)
      case "dark": appearance = NSAppearance(named: .darkAqua)
      default: appearance = nil
      }
      NSApp.appearance = appearance
      result(nil)
    }

    super.awakeFromNib()

    // FlutterAppDelegate renames the window to the bundle name while the app
    // launches, so set the title once launching has finished.
    NotificationCenter.default.addObserver(
      forName: NSApplication.didFinishLaunchingNotification,
      object: nil,
      queue: .main
    ) { [weak self] _ in
      self?.title = "Polaris"
    }

    // Keep the native title bar and traffic lights like the Sirius dashboard.
    setContentSize(NSSize(width: 690, height: 374))
    contentMinSize = NSSize(width: 300, height: 285)
    center()
    // Remember size and position across launches (overrides the defaults
    // above once a frame has been saved).
    setFrameAutosaveName("PolarisMainWindow")
  }
}
