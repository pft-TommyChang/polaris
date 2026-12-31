import 'package:flutter/material.dart'
    show ThemeMode, ValueChanged, VoidCallback;
import 'package:flutter/services.dart';

const _channel = MethodChannel('polaris/window');

/// Gives the native title bar the same light / dark look as the app
/// (MainFlutterWindow.swift). [ThemeMode.system] follows macOS again.
Future<void> setNativeAppearance(ThemeMode mode) async {
  try {
    await _channel.invokeMethod('setAppearance', mode.name);
  } on MissingPluginException {
    // Widget tests have no native window.
  }
}

/// Keeps Polaris' window above other apps' windows, or not (Always on Top);
/// the menu bar item's menu shows it checked.
Future<void> setAlwaysOnTop(bool on) async {
  try {
    await _channel.invokeMethod('setAlwaysOnTop', on);
  } on MissingPluginException {
    // Widget tests have no native window.
  }
}

/// Whether Polaris opens when the user logs in to macOS (System Settings →
/// General → Login Items, where it can also be changed); null where that
/// can't be read: before macOS 13, or in widget tests.
Future<bool?> launchAtLogin() async {
  try {
    return await _channel.invokeMethod<bool>('launchAtLogin');
  } on MissingPluginException {
    return null;
  } on PlatformException {
    return null;
  }
}

/// Adds Polaris to the login items, or removes it; answers whether it opens
/// at login now (still false if macOS wants it approved in System Settings,
/// which then opens at Login Items), or null if macOS refused.
Future<bool?> setLaunchAtLogin(bool on) async {
  try {
    return await _channel.invokeMethod<bool>('setLaunchAtLogin', on);
  } on MissingPluginException {
    return null;
  } on PlatformException {
    return null;
  }
}

/// The red number on Polaris' Dock icon; 0 removes it.
Future<void> setDockBadge(int count) async {
  try {
    await _channel.invokeMethod('setDockBadge', count);
  } on MissingPluginException {
    // Widget tests have no Dock.
  }
}

/// Shows [count] on the Dock icon for [seconds] (Setting → Badge → Show
/// Test Badge), then the real badge again. [NotificationResult.denied]:
/// macOS hides Polaris' badges (System Settings → Notifications → Polaris
/// → Badge application icon).
Future<NotificationResult> testDockBadge({
  int count = 8,
  double seconds = 5,
}) async {
  try {
    final result = await _channel.invokeMethod<String>('testDockBadge', {
      'count': count,
      'seconds': seconds,
    });
    return result == 'denied'
        ? NotificationResult.denied
        : NotificationResult.posted;
  } on MissingPluginException {
    return NotificationResult.failed;
  } on PlatformException {
    return NotificationResult.failed;
  }
}

/// Puts a PNG image on the macOS clipboard (right-click → Copy as Image); false
/// if it couldn't (e.g. in widget tests, with no native window).
Future<bool> copyImageToClipboard(Uint8List png) async {
  try {
    await _channel.invokeMethod('copyImage', png);
    return true;
  } on MissingPluginException {
    return false;
  } on PlatformException {
    return false;
  }
}

/// One dashboard card in the menu bar item's menu (Projects): its repo
/// name, its tags (none = every issue), its header total (null while
/// loading) and its red New count (unassigned issues). Picking it sends
/// `menuBarOpen` with `project:[index]`.
typedef MenuBarProject = ({
  String name,
  List<String> tags,
  int? count,
  int unassigned,
});

/// An unread @mention in the menu bar item's menu: its title and, under
/// it, where, who and when. Picking it sends `menuBarOpen` with
/// `mention:[id]`.
typedef MenuBarMention = ({String id, String title, String detail});

/// One work counter for Polaris' macOS menu bar item and its menu.
typedef MenuBarEntry = ({
  String id,
  String title,
  int? count,
  bool unseen,

  /// Shown in the menu bar itself, not only in the menu.
  bool inBar,

  /// The icon's color on a light / dark menu bar (ARGB).
  int lightColor,
  int darkColor,
});

/// Shows [entries] in the macOS menu bar (MainFlutterWindow.swift): the
/// [MenuBarEntry.inBar] ones as icon + count, all of them in its menu.
/// None in the bar removes the item, unless [star]: then the bar shows
/// Polaris' star (compact mode, every counter at 0). [spacing]: points
/// between two counters in the bar. [projects]: the cards, listed in the
/// menu under the counters. [account]: the signed-in login, the counters'
/// header in the menu. [mentions]: the unread @mentions shown (up to 10),
/// of [mentionCount] in all; a Mentions section only while there are some.
/// [mentionsInBar]: an @ and [mentionCount] in the bar too, after the
/// counters, in [mentionLightColor] / [mentionDarkColor] (ARGB).
Future<void> updateMenuBar(
  List<MenuBarEntry> entries, {
  double spacing = 6,
  bool star = false,
  List<MenuBarProject> projects = const [],
  String? account,
  List<MenuBarMention> mentions = const [],
  int mentionCount = 0,
  bool mentionsInBar = false,
  int mentionLightColor = 0,
  int mentionDarkColor = 0,
}) async {
  try {
    await _channel.invokeMethod('setMenuBar', {
      'spacing': spacing,
      'star': star,
      'account': account,
      'mentionCount': mentionCount,
      'mentionsInBar': mentionsInBar,
      'mentionLightColor': mentionLightColor,
      'mentionDarkColor': mentionDarkColor,
      'mentions': [
        for (final mention in mentions)
          {'id': mention.id, 'title': mention.title, 'detail': mention.detail},
      ],
      'projects': [
        for (final project in projects)
          {
            'name': project.name,
            'tags': project.tags,
            'count': project.count,
            'unassigned': project.unassigned,
          },
      ],
      'entries': [
        for (final entry in entries)
          {
            'id': entry.id,
            'title': entry.title,
            'count': entry.count,
            'unseen': entry.unseen,
            'inBar': entry.inBar,
            'lightColor': entry.lightColor,
            'darkColor': entry.darkColor,
          },
      ],
    });
  } on MissingPluginException {
    // Widget tests have no menu bar.
  }
}

ValueChanged<String>? _onMenuBarOpen;
VoidCallback? _onMenuBarCheckUpdates;
VoidCallback? _onMenuBarAlwaysOnTop;
ValueChanged<NotificationTap>? _onNotificationOpen;

void _listen() => _channel.setMethodCallHandler(
  _onMenuBarOpen == null &&
          _onMenuBarCheckUpdates == null &&
          _onMenuBarAlwaysOnTop == null &&
          _onNotificationOpen == null
      ? null
      : (call) async {
          switch (call.method) {
            case 'menuBarOpen':
              _onMenuBarOpen?.call(call.arguments as String);
            case 'menuBarCheckUpdates':
              _onMenuBarCheckUpdates?.call();
            case 'menuBarAlwaysOnTop':
              _onMenuBarAlwaysOnTop?.call();
            case 'notificationOpen':
              final arguments = Map<String, Object?>.from(
                call.arguments as Map,
              );
              _onNotificationOpen?.call((
                kind: arguments['kind'] as String?,
                url: switch (arguments['url']) {
                  final String url => Uri.tryParse(url),
                  _ => null,
                },
              ));
          }
        },
);

/// [onOpen] runs with an entry's id when it's picked from the menu bar
/// item's menu; null stops listening.
void onMenuBarOpen(ValueChanged<String>? onOpen) {
  _onMenuBarOpen = onOpen;
  _listen();
}

/// [onCheck] runs when Check for Updates… is picked from the menu bar
/// item's menu (the window is already brought up); null stops listening.
void onMenuBarCheckUpdates(VoidCallback? onCheck) {
  _onMenuBarCheckUpdates = onCheck;
  _listen();
}

/// [onToggle] runs when Always on Top is picked from the menu bar item's
/// menu; null stops listening.
void onMenuBarAlwaysOnTop(VoidCallback? onToggle) {
  _onMenuBarAlwaysOnTop = onToggle;
  _listen();
}

/// A clicked notification: what posted it ([NotifyKind] name, or null for
/// Send Test) and what it's about.
typedef NotificationTap = ({String? kind, Uri? url});

/// [onOpen] runs when one of Polaris' notifications is clicked; null stops
/// listening.
void onNotificationOpen(ValueChanged<NotificationTap>? onOpen) {
  _onNotificationOpen = onOpen;
  _listen();
}

/// What became of a notification posted by [postNotification].
enum NotificationResult {
  /// Handed to macOS (it may still be hidden by Focus).
  posted,

  /// Turned off for Polaris in System Settings → Notifications, or the
  /// user said Don't Allow.
  denied,

  /// No native side (widget tests) or macOS refused it.
  failed,
}

/// Posts a macOS notification (MainFlutterWindow.swift); the first one asks
/// the user to allow Polaris' notifications. [kind] and [url] come back
/// through [onNotificationOpen] when it's clicked.
Future<NotificationResult> postNotification({
  required String title,
  String? subtitle,
  required String body,
  String? kind,
  Uri? url,
}) async {
  try {
    final result = await _channel.invokeMethod<String>('notify', {
      'title': title,
      'subtitle': ?subtitle,
      'body': body,
      'kind': ?kind,
      'url': ?url?.toString(),
    });
    return NotificationResult.values.asNameMap()[result] ??
        NotificationResult.failed;
  } on MissingPluginException {
    return NotificationResult.failed;
  } on PlatformException {
    return NotificationResult.failed;
  }
}

/// Opens System Settings → Notifications at Polaris.
Future<void> openNotificationSettings() async {
  try {
    await _channel.invokeMethod('openNotificationSettings');
  } on MissingPluginException {
    // Widget tests have no System Settings.
  }
}
