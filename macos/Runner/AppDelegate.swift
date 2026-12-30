import Cocoa
import FlutterMacOS

@main
class AppDelegate: FlutterAppDelegate {
  /// Quits with the window, unless Polaris shows in the menu bar.
  override func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
    !sender.windows.contains { ($0 as? MainFlutterWindow)?.keepsRunningWhenClosed == true }
  }

  /// Dock icon clicked while the window is hidden (closed with the menu
  /// bar item showing): bring it back.
  override func applicationShouldHandleReopen(
    _ sender: NSApplication, hasVisibleWindows flag: Bool
  ) -> Bool {
    if !flag {
      sender.windows.compactMap { $0 as? MainFlutterWindow }.first?.reveal()
    }
    return true
  }

  override func applicationSupportsSecureRestorableState(_ app: NSApplication) -> Bool {
    return true
  }
}
