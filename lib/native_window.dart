import 'package:flutter/material.dart' show ThemeMode;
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
