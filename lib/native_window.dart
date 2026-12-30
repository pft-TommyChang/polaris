import 'package:flutter/material.dart' show ThemeMode, ValueChanged;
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
/// None in the bar removes the item. [spacing]: points between two
/// counters in the bar.
Future<void> updateMenuBar(
  List<MenuBarEntry> entries, {
  double spacing = 6,
}) async {
  try {
    await _channel.invokeMethod('setMenuBar', {
      'spacing': spacing,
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

/// [onOpen] runs with an entry's id when it's picked from the menu bar
/// item's menu; null stops listening.
void onMenuBarOpen(ValueChanged<String>? onOpen) =>
    _channel.setMethodCallHandler(
      onOpen == null
          ? null
          : (call) async {
              if (call.method == 'menuBarOpen') {
                onOpen(call.arguments as String);
              }
            },
    );
