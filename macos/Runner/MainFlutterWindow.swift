import Cocoa
import FlutterMacOS
import ServiceManagement
import UserNotifications

class MainFlutterWindow: NSWindow {
  private var menuBar: MenuBarController?
  private var notifications: NotificationController?
  /// The Dock badge Dart asked for; shown again once a test badge ends.
  private var dockBadge: String?
  private var testingDockBadge = false
  private var dockBadgeTest = 0

  /// With the menu bar item showing, the close button (and ⌘W) only hides
  /// the window: Polaris keeps counting in the menu bar, and Open Polaris
  /// (or the Dock icon) brings it back. Without it, closing quits as before.
  override func performClose(_ sender: Any?) {
    if keepsRunningWhenClosed {
      orderOut(sender)
    } else {
      super.performClose(sender)
    }
  }

  /// The menu bar item is showing: closing the window mustn't quit.
  var keepsRunningWhenClosed: Bool { menuBar?.isShowing == true }

  /// Back from being hidden by [performClose].
  func reveal() {
    NSApp.activate(ignoringOtherApps: true)
    makeKeyAndOrderFront(nil)
  }

  override func awakeFromNib() {
    let flutterViewController = FlutterViewController()
    let windowFrame = self.frame
    self.contentViewController = flutterViewController
    self.setFrame(windowFrame, display: true)

    RegisterGeneratedPlugins(registry: flutterViewController)
    // Closed some other way while the menu bar item shows, it can still be
    // brought back.
    isReleasedWhenClosed = false

    let channel = FlutterMethodChannel(
      name: "polaris/window",
      binaryMessenger: flutterViewController.engine.binaryMessenger
    )
    let menuBar = MenuBarController(channel: channel, window: self)
    self.menuBar = menuBar
    let notifications = NotificationController(channel: channel)
    self.notifications = notifications
    channel.setMethodCallHandler { call, result in
      switch call.method {
      // A red dot lit (Setting → Notifications), or Send Test.
      case "notify":
        notifications.post(call.arguments as? [String: Any] ?? [:], result: result)
      // Always on Top (Setting, a card's right-click menu, the menu bar
      // item's menu): float above other apps' windows.
      case "setAlwaysOnTop":
        let on = call.arguments as? Bool ?? false
        self.level = on ? .floating : .normal
        menuBar.alwaysOnTop = on
        result(nil)
      // Setting → General → Launch at Login: macOS' login items own it (the
      // user can change it in System Settings too), so it isn't saved here.
      // nil before macOS 13 (no SMAppService): the row isn't shown.
      case "launchAtLogin":
        if #available(macOS 13.0, *) {
          result(SMAppService.mainApp.status == .enabled)
        } else {
          result(nil)
        }
      case "setLaunchAtLogin":
        guard #available(macOS 13.0, *) else {
          result(nil)
          return
        }
        let service = SMAppService.mainApp
        do {
          if call.arguments as? Bool ?? false {
            if service.status != .enabled { try service.register() }
          } else if service.status != .notRegistered {
            try service.unregister()
          }
        } catch {
          result(
            FlutterError(
              code: "login_item", message: error.localizedDescription, details: nil))
          return
        }
        // Turned off in System Settings before: macOS wants it approved there.
        if service.status == .requiresApproval {
          SMAppService.openSystemSettingsLoginItems()
        }
        result(service.status == .enabled)
      // The Dock icon's red number (Setting → Notifications → Dock Badge).
      case "setDockBadge":
        let count = call.arguments as? Int ?? 0
        // macOS hides the Dock badge of an app not allowed to badge
        // (System Settings → Notifications): ask the first time there's one.
        if count > 0 { notifications.requestBadge() }
        self.dockBadge = count > 0 ? "\(count)" : nil
        if !self.testingDockBadge { NSApp.dockTile.badgeLabel = self.dockBadge }
        result(nil)
      // Setting → Badge → Show Test Badge: a sample number for a few
      // seconds, then the real one again (even if it changed meanwhile).
      case "testDockBadge":
        let arguments = call.arguments as? [String: Any]
        let count = arguments?["count"] as? Int ?? 8
        let seconds = arguments?["seconds"] as? Double ?? 5
        self.testingDockBadge = true
        self.dockBadgeTest += 1
        let test = self.dockBadgeTest
        NSApp.dockTile.badgeLabel = "\(count)"
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds) {
          // A newer test restarted the clock.
          guard test == self.dockBadgeTest else { return }
          self.testingDockBadge = false
          NSApp.dockTile.badgeLabel = self.dockBadge
        }
        // "shown", or "denied" when macOS hides Polaris' badges.
        notifications.requestBadge { allowed in result(allowed ? "shown" : "denied") }
      case "openNotificationSettings":
        NotificationController.openSettings()
        result(nil)
      // The work counters in the macOS menu bar (Setting → Menu Bar).
      case "setMenuBar":
        let arguments = call.arguments as? [String: Any]
        menuBar.update(
          arguments?["entries"] as? [[String: Any]] ?? [],
          spacing: arguments?["spacing"] as? Double ?? 6,
          star: arguments?["star"] as? Bool ?? false,
          projects: arguments?["projects"] as? [[String: Any]] ?? [],
          account: arguments?["account"] as? String,
          mentions: arguments?["mentions"] as? [[String: Any]] ?? [],
          mentionCount: arguments?["mentionCount"] as? Int ?? 0,
          mentionsInBar: arguments?["mentionsInBar"] as? Bool ?? false,
          mentionColors: (
            arguments?["mentionLightColor"] as? Int ?? 0,
            arguments?["mentionDarkColor"] as? Int ?? 0
          ))
        result(nil)
      // Settings → Theme also restyles the native title bar, like Sirius.
      // "system" clears the override so the window follows macOS again.
      case "setAppearance":
        let appearance: NSAppearance?
        switch call.arguments as? String {
        case "light": appearance = NSAppearance(named: .aqua)
        case "dark": appearance = NSAppearance(named: .darkAqua)
        default: appearance = nil
        }
        NSApp.appearance = appearance
        result(nil)
      // Right-click → Copy as Image: a card's PNG onto the clipboard, as an
      // image (most apps) and as PNG data (the rest).
      case "copyImage":
        guard let png = call.arguments as? FlutterStandardTypedData,
              let image = NSImage(data: png.data)
        else {
          result(FlutterError(code: "bad_image", message: nil, details: nil))
          return
        }
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.writeObjects([image])
        pasteboard.setData(png.data, forType: .png)
        result(nil)
      default:
        result(FlutterMethodNotImplemented)
      }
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

/// Polaris' macOS notifications: asks to allow them on the first one, shows
/// them even while Polaris is in front, and tells Dart which was clicked.
final class NotificationController: NSObject, UNUserNotificationCenterDelegate {
  private let channel: FlutterMethodChannel
  private var center: UNUserNotificationCenter { .current() }

  init(channel: FlutterMethodChannel) {
    self.channel = channel
    super.init()
    center.delegate = self
  }

  /// Arguments: title, body, and optionally subtitle, kind and url (sent
  /// back when clicked). Answers "posted", "denied" or "failed".
  func post(_ arguments: [String: Any], result: @escaping FlutterResult) {
    center.requestAuthorization(options: Self.options) { granted, _ in
      guard granted else {
        DispatchQueue.main.async { result("denied") }
        return
      }
      let content = UNMutableNotificationContent()
      content.title = arguments["title"] as? String ?? "Polaris"
      if let subtitle = arguments["subtitle"] as? String { content.subtitle = subtitle }
      content.body = arguments["body"] as? String ?? ""
      content.sound = .default
      var info: [String: String] = [:]
      if let kind = arguments["kind"] as? String {
        info["kind"] = kind
        // One group per kind in Notification Center.
        content.threadIdentifier = kind
      }
      if let url = arguments["url"] as? String { info["url"] = url }
      content.userInfo = info
      let request = UNNotificationRequest(
        identifier: UUID().uuidString, content: content, trigger: nil)
      self.center.add(request) { error in
        DispatchQueue.main.async { result(error == nil ? "posted" : "failed") }
      }
    }
  }

  /// Alerts, sounds and the Dock badge (hidden by macOS without .badge).
  private static let options: UNAuthorizationOptions = [.alert, .sound, .badge]

  /// Asks to allow Polaris' notifications and badge (only the first time
  /// does macOS ask the user); [done] says whether the Dock badge shows.
  func requestBadge(_ done: ((Bool) -> Void)? = nil) {
    center.requestAuthorization(options: Self.options) { _, _ in
      self.center.getNotificationSettings { settings in
        let allowed = settings.badgeSetting == .enabled
        DispatchQueue.main.async { done?(allowed) }
      }
    }
  }

  /// System Settings → Notifications, at Polaris.
  static func openSettings() {
    let id = Bundle.main.bundleIdentifier ?? ""
    let urls = [
      "x-apple.systempreferences:com.apple.Notifications-Settings.extension?id=\(id)",
      "x-apple.systempreferences:com.apple.preference.notifications",
    ]
    for case let url? in urls.map(URL.init(string:)) where NSWorkspace.shared.open(url) {
      return
    }
  }

  /// Shown as a banner even while Polaris is the active app.
  func userNotificationCenter(
    _ center: UNUserNotificationCenter, willPresent notification: UNNotification,
    withCompletionHandler completionHandler:
      @escaping (UNNotificationPresentationOptions) -> Void
  ) {
    completionHandler([.banner, .list, .sound])
  }

  func userNotificationCenter(
    _ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
    withCompletionHandler completionHandler: @escaping () -> Void
  ) {
    if response.actionIdentifier == UNNotificationDefaultActionIdentifier {
      channel.invokeMethod("notificationOpen", arguments: response.notification.request.content.userInfo)
    }
    completionHandler()
  }
}

/// Polaris' menu bar item, Git Notify style: each chosen work counter as a
/// colored icon and its count (a red dot on the icon while it has new
/// items). Clicking it lists all three; picking one opens it on GitHub.
final class MenuBarController: NSObject {
  private let channel: FlutterMethodChannel
  private weak var window: NSWindow?
  private var statusItem: NSStatusItem?
  private var entries: [[String: Any]] = []
  /// The signed-in GitHub login: the counters' section header.
  private var account: String?
  /// The dashboard's cards: name, tags, count (or null), unassigned.
  private var projects: [[String: Any]] = []
  /// Unread @mentions shown (id, title, detail), of [mentionCount].
  private var mentions: [[String: Any]] = []
  private var mentionCount = 0
  /// The @ as a counter entry (icon, colors, count) for the bar and the
  /// menu's Mentions of Me row.
  private var mentionEntry: [String: Any] = [:]

  /// Menu bar icon size (points), about the height of other apps' icons.
  private static let barIconSize: CGFloat = 15
  /// Between an icon and its count.
  private static let countGap: CGFloat = 4

  /// Whether Polaris has an item in the menu bar right now.
  var isShowing: Bool { statusItem != nil }

  /// Always on Top, checked in the menu.
  var alwaysOnTop = false {
    didSet { statusItem?.menu = makeMenu() }
  }

  init(channel: FlutterMethodChannel, window: NSWindow) {
    self.channel = channel
    self.window = window
  }

  /// Entries: id, title, count (or null), unseen, inBar, lightColor and
  /// darkColor (ARGB). None in the bar removes the item. [spacing]: points
  /// between two counters in the bar (Setting → Menu Bar).
  /// [star]: nothing in the bar but Polaris' star (compact mode, every
  /// counter at 0).
  /// [projects]: the dashboard's cards, listed under the counters.
  func update(
    _ entries: [[String: Any]], spacing: Double, star: Bool = false,
    projects: [[String: Any]] = [], account: String? = nil,
    mentions: [[String: Any]] = [], mentionCount: Int = 0,
    mentionsInBar: Bool = false, mentionColors: (Int, Int) = (0, 0)
  ) {
    self.entries = entries
    self.account = account
    self.projects = projects
    self.mentions = mentions
    self.mentionCount = mentionCount
    // Setting → Menu Bar → Mentions: @ and the count after the counters.
    mentionEntry = [
      "id": "mentions", "title": "Mentions", "count": mentionCount,
      "unseen": mentionCount > 0,
      "lightColor": mentionColors.0, "darkColor": mentionColors.1,
    ]
    let inBar =
      entries.filter { $0["inBar"] as? Bool == true }
      + (mentionsInBar ? [mentionEntry] : [])
    guard !inBar.isEmpty || star else {
      if let item = statusItem { NSStatusBar.system.removeStatusItem(item) }
      statusItem = nil
      return
    }
    let item =
      statusItem ?? NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    statusItem = item
    if inBar.isEmpty {
      item.button?.title = ""
      item.button?.image = Self.starImage()
      item.button?.imagePosition = .imageOnly
      item.button?.setAccessibilityLabel("Polaris: nothing waiting")
      item.menu = makeMenu()
      return
    }
    // One image, not a title: macOS dims a status item's image on an
    // inactive display (like the other apps' items), but draws a styled
    // title in exactly the colors given.
    item.button?.title = ""
    item.button?.image = barImage(barTitle(inBar, spacing: CGFloat(spacing)))
    item.button?.imagePosition = .imageOnly
    item.button?.setAccessibilityLabel(
      inBar.map { "\($0["title"] as? String ?? ""): \(countText($0))" }
        .joined(separator: ", "))
    item.menu = makeMenu()
  }

  /// Polaris, the north star: a four-pointed star, as a template so it
  /// takes the menu bar's color (and dims on an inactive display).
  private static func starImage() -> NSImage {
    let side = barIconSize + 1
    let image = NSImage(size: NSSize(width: side, height: side), flipped: false) { rect in
      let c = NSPoint(x: rect.midX, y: rect.midY)
      let outer = rect.width / 2
      let inner = outer * 0.26
      let path = NSBezierPath()
      // A symmetric cross: all four points the same length.
      let tips: [(CGFloat, CGFloat)] = [(0, 1), (1, 0), (0, -1), (-1, 0)]
      for (index, tip) in tips.enumerated() {
        let point = NSPoint(x: c.x + tip.0 * outer, y: c.y + tip.1 * outer)
        index == 0 ? path.move(to: point) : path.line(to: point)
        let next = tips[(index + 1) % tips.count]
        // The waist between this point and the next.
        let mid = NSPoint(
          x: c.x + (tip.0 + next.0 == 0 ? 0 : (tip.0 + next.0) > 0 ? inner : -inner),
          y: c.y + (tip.1 + next.1 == 0 ? 0 : (tip.1 + next.1) > 0 ? inner : -inner))
        path.line(to: mid)
      }
      path.close()
      NSColor.black.setFill()
      path.fill()
      return true
    }
    image.isTemplate = true
    image.accessibilityDescription = "Polaris"
    return image
  }

  private func countText(_ entry: [String: Any]) -> String {
    (entry["count"] as? Int).map(String.init) ?? "–"
  }

  /// "◉ 0 ⤴ 1": icon, a 4 pt gap, the count; [spacing] before the next.
  /// [title] (icons and counts) drawn into an image of the menu bar's
  /// height. Drawn when shown, so its colors follow the menu bar's
  /// appearance (white counts on a dark bar).
  private func barImage(_ title: NSAttributedString) -> NSImage {
    let textSize = title.size()
    let height = max(NSStatusBar.system.thickness, ceil(textSize.height))
    let size = NSSize(width: ceil(textSize.width), height: height)
    let image = NSImage(size: size, flipped: false) { rect in
      title.draw(at: NSPoint(x: 0, y: (rect.height - textSize.height) / 2))
      return true
    }
    image.isTemplate = false
    return image
  }

  private func barTitle(_ inBar: [[String: Any]], spacing: CGFloat) -> NSAttributedString {
    // The menu bar's own font and size, like other apps' text there, with
    // even-width digits so the next icon doesn't shift as counts change.
    let font = NSFont.monospacedDigitSystemFont(
      ofSize: NSFont.menuBarFont(ofSize: 0).pointSize, weight: .regular)
    let title = NSMutableAttributedString()
    for (index, entry) in inBar.enumerated() {
      title.append(attachment(icon(entry, size: Self.barIconSize), font: font))
      // Kerning doesn't move an image attachment: a clear spacer does.
      title.append(
        attachment(NSImage(size: NSSize(width: Self.countGap, height: 1)), font: font))
      let last = index == inBar.count - 1
      title.append(
        NSAttributedString(
          string: countText(entry),
          attributes: [.font: font, .foregroundColor: NSColor.labelColor]))
      if !last {
        title.addAttribute(
          .kern, value: spacing,
          range: NSRange(location: title.length - 1, length: 1))
      }
    }
    return title
  }

  /// [image] inline with text in [font], centered on its capitals.
  private func attachment(_ image: NSImage, font: NSFont) -> NSAttributedString {
    let attachment = NSTextAttachment()
    attachment.image = image
    let size = image.size
    attachment.bounds = NSRect(
      x: 0, y: (font.capHeight - size.height) / 2, width: size.width, height: size.height)
    return NSAttributedString(attachment: attachment)
  }

  /// The counter's icon with a red dot while unseen: in its color when it
  /// has items, the menu bar's text color (white on a dark bar) at 0.
  private func icon(_ entry: [String: Any], size: CGFloat) -> NSImage {
    let color =
      (entry["count"] as? Int ?? 0) > 0
      ? NSColor(name: nil) { appearance in
        let dark = appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
        return Self.color(argb: entry[dark ? "darkColor" : "lightColor"] as? Int ?? 0)
      } : NSColor.labelColor
    let base: NSImage
    // Issues: GitHub's open-issue ring. PRs waiting on me: its PR mark. My
    // PRs: the PR mark with a "+". The PR marks fill their square, so half
    // a point smaller looks as big as the ring.
    switch entry["id"] as? String {
    case "assignedIssues":
      let config = NSImage.SymbolConfiguration(pointSize: size, weight: .bold)
        .applying(NSImage.SymbolConfiguration(paletteColors: [color]))
      base =
        NSImage(
          systemSymbolName: "smallcircle.filled.circle",
          accessibilityDescription: entry["title"] as? String
        )?.withSymbolConfiguration(config) ?? NSImage()
    case "actionPrs":
      base = Self.pullRequestIcon(color: color, size: size - 0.5)
    case "mentions":
      let config = NSImage.SymbolConfiguration(pointSize: size - 1, weight: .bold)
        .applying(NSImage.SymbolConfiguration(paletteColors: [color]))
      base =
        NSImage(systemSymbolName: "at", accessibilityDescription: "Mentions")?
        .withSymbolConfiguration(config) ?? NSImage()
    default:
      base = Self.pullRequestIcon(color: color, size: size - 0.5, created: true)
    }
    guard entry["unseen"] as? Bool == true else { return base }
    // The dot sits off the icon's top-right corner, clear of it: the canvas
    // grows right for it, and up and down alike so the icon stays centered.
    // Kept short so the bar's 22-point height still fits it.
    let side = (base.size.width * 0.35).rounded()
    let padX = (side * 0.8).rounded()
    let padY = (side * 0.6).rounded()
    let canvas = NSSize(width: base.size.width + padX, height: base.size.height + 2 * padY)
    let dot = NSImage(size: canvas, flipped: false) { rect in
      base.draw(
        in: NSRect(x: 0, y: padY, width: base.size.width, height: base.size.height))
      NSColor.systemRed.setFill()
      NSBezierPath(
        ovalIn: NSRect(x: rect.maxX - side, y: rect.maxY - side, width: side, height: side)
      ).fill()
      return true
    }
    return dot
  }

  /// GitHub's pull-request mark, as the app draws it (work_counters.dart's
  /// PullRequestIconPainter): no SF Symbol looks like it.
  /// [created]: a "+" for the bottom-right ring (Created PRs).
  private static func pullRequestIcon(
    color: NSColor, size: CGFloat, created: Bool = false
  ) -> NSImage {
    NSImage(size: NSSize(width: size, height: size), flipped: true) { rect in
      let scale = rect.width / 16
      let transform = NSAffineTransform()
      transform.scale(by: scale)
      transform.concat()
      color.setStroke()
      func ring(_ x: CGFloat, _ y: CGFloat) {
        stroke(NSBezierPath(ovalIn: NSRect(x: x - 1.9, y: y - 1.9, width: 3.8, height: 3.8)))
      }
      func stroke(_ path: NSBezierPath) {
        path.lineWidth = 1.8
        path.lineCapStyle = .round
        path.lineJoinStyle = .round
        path.stroke()
      }
      ring(4, 3.25)
      ring(4, 12.75)
      if created {
        let plus = NSBezierPath()
        plus.move(to: NSPoint(x: 12, y: 10.5))
        plus.line(to: NSPoint(x: 12, y: 15))
        plus.move(to: NSPoint(x: 9.75, y: 12.75))
        plus.line(to: NSPoint(x: 14.25, y: 12.75))
        stroke(plus)
      } else {
        ring(12, 12.75)
      }
      let branch = NSBezierPath()
      branch.move(to: NSPoint(x: 4, y: 5.15))
      branch.line(to: NSPoint(x: 4, y: 10.85))
      stroke(branch)
      let back = NSBezierPath()
      back.move(to: NSPoint(x: 12, y: created ? 8.5 : 10.85))
      back.line(to: NSPoint(x: 12, y: 6))
      back.curve(
        to: NSPoint(x: 9.25, y: 3.25), controlPoint1: NSPoint(x: 12, y: 4.5),
        controlPoint2: NSPoint(x: 10.75, y: 3.25))
      back.line(to: NSPoint(x: 7.5, y: 3.25))
      stroke(back)
      let arrow = NSBezierPath()
      arrow.move(to: NSPoint(x: 9.5, y: 1.25))
      arrow.line(to: NSPoint(x: 7.5, y: 3.25))
      arrow.line(to: NSPoint(x: 9.5, y: 5.25))
      stroke(arrow)
      return true
    }
  }

  private static func color(argb: Int) -> NSColor {
    NSColor(
      srgbRed: CGFloat((argb >> 16) & 0xff) / 255,
      green: CGFloat((argb >> 8) & 0xff) / 255,
      blue: CGFloat(argb & 0xff) / 255,
      alpha: CGFloat((argb >> 24) & 0xff) / 255)
  }

  /// A small gray group title (macOS 14+), or a disabled item before.
  private static func sectionHeader(_ title: String) -> NSMenuItem {
    if #available(macOS 14.0, *) { return .sectionHeader(title: title) }
    let header = NSMenuItem(title: title, action: nil, keyEquivalent: "")
    header.isEnabled = false
    return header
  }

  /// A project row's second line: its labels, or All labels.
  private static func projectDetail(_ project: [String: Any]) -> String {
    let tags = project["tags"] as? [String] ?? []
    return tags.isEmpty ? "All labels" : tags.joined(separator: ", ")
  }

  /// A menu row: [title] left, [count] right.
  private func countedItem(title: String, count: String, action: Selector) -> NSMenuItem {
    let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
    item.target = self
    if #available(macOS 14.0, *) {
      // A menu badge sits at the menu's right edge, in line with the
      // shortcuts below. A string one: count badges hide 0.
      item.badge = NSMenuItemBadge(string: count)
    } else {
      // Before badges: the count at a tab stop, roughly right-aligned.
      let paragraph = NSMutableParagraphStyle()
      paragraph.tabStops = [NSTextTab(textAlignment: .right, location: 200)]
      let font = NSFont.menuFont(ofSize: 0)
      let text = NSMutableAttributedString(
        string: "\(title)\t", attributes: [.font: font, .paragraphStyle: paragraph])
      text.append(
        NSAttributedString(
          string: count,
          attributes: [
            .font: NSFont.monospacedDigitSystemFont(ofSize: font.pointSize, weight: .regular),
            .foregroundColor: NSColor.secondaryLabelColor,
            .paragraphStyle: paragraph,
          ]))
      item.attributedTitle = text
    }
    return item
  }

  /// Open Polaris, every counter (title left, count right), the cards
  /// (Projects: name, tags, total), Always on Top and Check for Updates…,
  /// Quit Polaris; a separator between each part.
  private func makeMenu() -> NSMenu {
    let menu = NSMenu()
    let show = NSMenuItem(
      title: "Open Polaris", action: #selector(showWindow), keyEquivalent: "")
    show.target = self
    menu.addItem(show)
    menu.addItem(.separator())
    // Whose counters these are, like the Projects header below.
    if let account {
      menu.addItem(Self.sectionHeader(account))
    }
    for entry in entries {
      let item = countedItem(
        title: entry["title"] as? String ?? "", count: countText(entry),
        action: #selector(open(_:)))
      item.representedObject = entry["id"]
      item.image = icon(entry, size: 13)
      menu.addItem(item)
    }
    // Always, 0 too, like the counters: opens GitHub's mentions.
    if account != nil {
      let item = countedItem(
        title: "Mentions of Me", count: "\(mentionCount)", action: #selector(open(_:)))
      item.representedObject = "mentions:all"
      item.image = icon(mentionEntry, size: 13)
      menu.addItem(item)
    }
    addMentions(to: menu)
    if !projects.isEmpty {
      menu.addItem(.separator())
      menu.addItem(Self.sectionHeader("Projects"))
      // Drawn rows (ProjectMenuRow): a menu item has one badge and it
      // can't be red, but the card's red New count goes next to its total.
      // Picking one opens what its card's total counts, on GitHub.
      for (index, project) in projects.enumerated() {
        let item = NSMenuItem(
          title: project["name"] as? String ?? "", action: #selector(open(_:)),
          keyEquivalent: "")
        item.target = self
        item.representedObject = "project:\(index)"
        let row = ProjectMenuRow(
          name: item.title, detail: Self.projectDetail(project), count: countText(project),
          fresh: project["unassigned"] as? Int ?? 0)
        // The red New count opens the card's unassigned issues.
        row.onNew = { [weak self] in
          self?.channel.invokeMethod("menuBarOpen", arguments: "projectNew:\(index)")
        }
        item.view = row
        menu.addItem(item)
      }
    }
    menu.addItem(.separator())
    let onTop = NSMenuItem(
      title: "Always on Top", action: #selector(toggleAlwaysOnTop), keyEquivalent: "")
    onTop.target = self
    onTop.state = alwaysOnTop ? .on : .off
    menu.addItem(onTop)
    let update = NSMenuItem(
      title: "Check for Updates…", action: #selector(checkForUpdates), keyEquivalent: "")
    update.target = self
    menu.addItem(update)
    // The window's close button no longer quits while this item shows.
    menu.addItem(
      NSMenuItem(
        title: "Quit Polaris", action: #selector(NSApplication.terminate(_:)),
        keyEquivalent: "q"))
    return menu
  }

  /// GitHub's purple, on a light or dark menu (the app's @ counter).
  private static let mentionColor = NSColor(name: nil) { appearance in
    appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
      ? MenuBarController.color(argb: 0xffab7df8)
      : MenuBarController.color(argb: 0xff8250df)
  }

  /// Only while there are unread @mentions: a Mentions section, one row
  /// each (title; where and who below it), "N more on GitHub…" past the
  /// ones sent, and Mark All as Read. Picking a row opens it and reads it.
  private func addMentions(to menu: NSMenu) {
    guard !mentions.isEmpty else { return }
    menu.addItem(.separator())
    menu.addItem(Self.sectionHeader("Mentions"))
    let config = NSImage.SymbolConfiguration(pointSize: 12, weight: .semibold)
      .applying(NSImage.SymbolConfiguration(paletteColors: [Self.mentionColor]))
    let icon = NSImage(systemSymbolName: "at", accessibilityDescription: "Mention")?
      .withSymbolConfiguration(config)
    for mention in mentions {
      let title = mention["title"] as? String ?? ""
      let detail = mention["detail"] as? String ?? ""
      // A long title would widen the whole menu: cut it short.
      let short = title.count > 60 ? String(title.prefix(59)) + "…" : title
      let item = NSMenuItem(title: short, action: #selector(open(_:)), keyEquivalent: "")
      item.target = self
      item.representedObject = "mention:\(mention["id"] as? String ?? "")"
      item.image = icon
      item.toolTip = title
      if #available(macOS 14.4, *) {
        item.subtitle = detail
      } else {
        item.toolTip = "\(title)\n\(detail)"
      }
      menu.addItem(item)
    }
    let more = mentionCount - mentions.count
    if more > 0 {
      let all = NSMenuItem(
        title: "\(more) more on GitHub…", action: #selector(open(_:)), keyEquivalent: "")
      all.target = self
      all.representedObject = "mentions:all"
      menu.addItem(all)
    }
    let read = NSMenuItem(
      title: "Mark All as Read", action: #selector(open(_:)), keyEquivalent: "")
    read.target = self
    read.representedObject = "mentions:read"
    read.image = NSImage(
      systemSymbolName: "checkmark.circle", accessibilityDescription: nil)
    menu.addItem(read)
  }

  @objc private func open(_ sender: NSMenuItem) {
    guard let id = sender.representedObject as? String else { return }
    channel.invokeMethod("menuBarOpen", arguments: id)
  }

  /// Dart flips the setting, saves it and sends it back (setAlwaysOnTop).
  @objc private func toggleAlwaysOnTop() {
    channel.invokeMethod("menuBarAlwaysOnTop", arguments: nil)
  }

  /// Brings the window up for the check's dialogs (Setting → About's).
  @objc private func checkForUpdates() {
    (window as? MainFlutterWindow)?.reveal()
    channel.invokeMethod("menuBarCheckUpdates", arguments: nil)
  }

  @objc private func showWindow() {
    (window as? MainFlutterWindow)?.reveal()
  }
}

/// A Projects row in the menu bar item's menu: the card's repo name and,
/// under it, smaller, its tags; at the right its red New count (if any)
/// and its total, as capsules like the menu's own badges. Draws its own
/// highlight and sends its item's action when clicked.
final class ProjectMenuRow: NSView {
  private let name: String
  private let detail: String
  private let count: String
  private let fresh: Int

  /// Clicking the red New count: opens the card's unassigned issues
  /// instead of its total.
  var onNew: (() -> Void)?
  /// Where the red New count was last drawn, and whether the pointer is
  /// on it (drawn brighter).
  private var newRect: NSRect?
  private var onNewBadge = false

  /// Where the menu's titles start (after the state and image columns),
  /// and where its badges end.
  private static let titleX: CGFloat = 16
  private static let badgeRight: CGFloat = 14
  private static let height: CGFloat = 34

  private static let nameFont = NSFont.menuFont(ofSize: 0)
  private static let detailFont = NSFont.menuFont(ofSize: NSFont.menuFont(ofSize: 0).pointSize - 3)
  private static let badgeFont = NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .semibold)

  init(name: String, detail: String, count: String, fresh: Int) {
    self.name = name
    self.detail = detail
    self.count = count
    self.fresh = fresh
    super.init(frame: .zero)
    let text = max(
      (name as NSString).size(withAttributes: [.font: Self.nameFont]).width,
      (detail as NSString).size(withAttributes: [.font: Self.detailFont]).width)
    var badges = Self.badgeSize(count).width
    if fresh > 0 { badges += Self.badgeSize("\(fresh)").width + 4 }
    frame = NSRect(
      x: 0, y: 0, width: ceil(Self.titleX + text + 24 + badges + Self.badgeRight),
      height: Self.height)
    autoresizingMask = [.width]
  }

  required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

  override var isFlipped: Bool { true }

  private static func badgeSize(_ text: String) -> NSSize {
    let width = (text as NSString).size(withAttributes: [.font: badgeFont]).width
    return NSSize(width: max(22, ceil(width) + 12), height: 17)
  }

  /// One capsule, right edge at [right], centered on the row.
  private func drawBadge(_ text: String, right: CGFloat, fill: NSColor, color: NSColor) -> CGFloat {
    let size = Self.badgeSize(text)
    let rect = NSRect(
      x: right - size.width, y: (bounds.height - size.height) / 2, width: size.width,
      height: size.height)
    fill.setFill()
    NSBezierPath(roundedRect: rect, xRadius: size.height / 2, yRadius: size.height / 2).fill()
    let attributes: [NSAttributedString.Key: Any] = [.font: Self.badgeFont, .foregroundColor: color]
    let textSize = (text as NSString).size(withAttributes: attributes)
    (text as NSString).draw(
      at: NSPoint(x: rect.midX - textSize.width / 2, y: rect.midY - textSize.height / 2),
      withAttributes: attributes)
    return rect.minX
  }

  override func draw(_ dirtyRect: NSRect) {
    let highlighted = enclosingMenuItem?.isHighlighted == true
    if highlighted {
      NSColor.selectedContentBackgroundColor.setFill()
      NSBezierPath(
        roundedRect: bounds.insetBy(dx: 5, dy: 0), xRadius: 4, yRadius: 4
      ).fill()
    }
    let nameColor: NSColor = highlighted ? .white : .labelColor
    let detailColor: NSColor = highlighted ? .white.withAlphaComponent(0.8) : .secondaryLabelColor
    // The total, then the red New count to its left.
    var right = bounds.maxX - Self.badgeRight
    right = drawBadge(
      count, right: right,
      fill: highlighted ? .white.withAlphaComponent(0.25) : .labelColor.withAlphaComponent(0.12),
      color: highlighted ? .white : .labelColor.withAlphaComponent(0.85))
    if fresh > 0 {
      // Same capsule as the total, on a muted red; brighter under the
      // pointer, since it opens something else.
      let size = Self.badgeSize("\(fresh)")
      right = drawBadge(
        "\(fresh)", right: right - 4,
        fill: NSColor.systemRed.withAlphaComponent(onNewBadge ? 0.9 : highlighted ? 0.75 : 0.55),
        color: .white.withAlphaComponent(onNewBadge ? 1 : 0.9))
      newRect = NSRect(
        x: right, y: (bounds.height - size.height) / 2, width: size.width, height: size.height)
    } else {
      newRect = nil
    }
    let textWidth = right - 8 - Self.titleX
    let nameHeight = (name as NSString).size(withAttributes: [.font: Self.nameFont]).height
    let detailHeight = (detail as NSString).size(withAttributes: [.font: Self.detailFont]).height
    let top = (bounds.height - nameHeight - detailHeight) / 2
    let clip = NSMutableParagraphStyle()
    clip.lineBreakMode = .byTruncatingTail
    (name as NSString).draw(
      in: NSRect(x: Self.titleX, y: top, width: textWidth, height: nameHeight),
      withAttributes: [.font: Self.nameFont, .foregroundColor: nameColor, .paragraphStyle: clip])
    (detail as NSString).draw(
      in: NSRect(x: Self.titleX, y: top + nameHeight, width: textWidth, height: detailHeight),
      withAttributes: [
        .font: Self.detailFont, .foregroundColor: detailColor, .paragraphStyle: clip,
      ])
  }

  // Redraw as the pointer comes and goes (the highlight).
  override func updateTrackingAreas() {
    super.updateTrackingAreas()
    trackingAreas.forEach(removeTrackingArea)
    addTrackingArea(
      NSTrackingArea(
        rect: .zero,
        options: [.mouseEnteredAndExited, .mouseMoved, .activeAlways, .inVisibleRect],
        owner: self))
  }

  /// The red New count, with a little room around it.
  private func isOnNew(_ event: NSEvent) -> Bool {
    guard let newRect else { return false }
    return newRect.insetBy(dx: -3, dy: -4).contains(convert(event.locationInWindow, from: nil))
  }

  override func mouseEntered(with event: NSEvent) { mouseMoved(with: event) }

  override func mouseMoved(with event: NSEvent) {
    let on = isOnNew(event)
    if on != onNewBadge { onNewBadge = on }
    needsDisplay = true
  }

  override func mouseExited(with event: NSEvent) {
    onNewBadge = false
    needsDisplay = true
  }

  override func mouseUp(with event: NSEvent) {
    guard let item = enclosingMenuItem else { return }
    let onNew = isOnNew(event) ? self.onNew : nil
    item.menu?.cancelTracking()
    if let onNew {
      onNew()
    } else if let action = item.action {
      NSApp.sendAction(action, to: item.target, from: item)
    }
  }
}
