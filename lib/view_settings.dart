import 'package:flutter/material.dart' show ThemeMode;

/// Display preferences from the Settings page, saved in `view.json`.
class ViewSettings {
  const ViewSettings({
    this.refreshMinutes = defaultRefreshMinutes,
    this.cardHeight = defaultCardHeight,
    this.showCounts = false,
    this.fullPage = false,
    this.themeMode = ThemeMode.system,
    this.showCountdown = false,
  });

  factory ViewSettings.fromJson(Map<String, dynamic> json) => ViewSettings(
    refreshMinutes: switch (json['refreshMinutes']) {
      final int minutes when refreshChoices.contains(minutes) => minutes,
      _ => defaultRefreshMinutes,
    },
    cardHeight: switch (json['cardHeight']) {
      final num height => height.toDouble().clamp(minCardHeight, maxCardHeight),
      _ => defaultCardHeight,
    },
    showCounts: json['showCounts'] == true,
    fullPage: json['fullPage'] == true,
    themeMode: ThemeMode.values.asNameMap()[json['theme']] ?? ThemeMode.system,
    showCountdown: json['showCountdown'] == true,
  );

  /// Auto-refresh choices in minutes; 0 turns auto-refresh off.
  static const refreshChoices = [5, 10, 30, 60, 0];
  static const defaultRefreshMinutes = 10;

  /// Same range and default as Sirius' card height setting.
  static const minCardHeight = 180.0;
  static const maxCardHeight = 400.0;
  static const defaultCardHeight = 220.0;

  /// Sirius' Layout menu: card heights by name.
  static const layouts = {
    'Tiny': 180.0,
    'Normal': defaultCardHeight,
    'Large': 300.0,
    'Largest': 400.0,
  };

  final int refreshMinutes;
  final double cardHeight;

  /// Numbers inside each bar segment, like Sirius' count option.
  final bool showCounts;

  /// One card per page, filling the window (Sirius' Full Page).
  final bool fullPage;

  /// Light, dark, or following macOS (Settings → Appearance).
  final ThemeMode themeMode;

  /// Time to the next auto-refresh beside the toolbar's refresh ring.
  final bool showCountdown;

  static String themeLabel(ThemeMode mode) => switch (mode) {
    ThemeMode.system => 'System',
    ThemeMode.light => 'Light',
    ThemeMode.dark => 'Dark',
  };

  /// `null` when auto-refresh is off.
  Duration? get refreshInterval =>
      refreshMinutes == 0 ? null : Duration(minutes: refreshMinutes);

  static String refreshLabel(int minutes) =>
      minutes == 0 ? 'Disable' : '${minutes}m';

  ViewSettings copyWith({
    int? refreshMinutes,
    double? cardHeight,
    bool? showCounts,
    bool? fullPage,
    ThemeMode? themeMode,
    bool? showCountdown,
  }) => ViewSettings(
    refreshMinutes: refreshMinutes ?? this.refreshMinutes,
    cardHeight: cardHeight ?? this.cardHeight,
    showCounts: showCounts ?? this.showCounts,
    fullPage: fullPage ?? this.fullPage,
    themeMode: themeMode ?? this.themeMode,
    showCountdown: showCountdown ?? this.showCountdown,
  );

  Map<String, Object> toJson() => {
    'refreshMinutes': refreshMinutes,
    'cardHeight': cardHeight,
    'showCounts': showCounts,
    'fullPage': fullPage,
    'theme': themeMode.name,
    'showCountdown': showCountdown,
  };

  @override
  bool operator ==(Object other) =>
      other is ViewSettings &&
      other.refreshMinutes == refreshMinutes &&
      other.cardHeight == cardHeight &&
      other.showCounts == showCounts &&
      other.fullPage == fullPage &&
      other.themeMode == themeMode &&
      other.showCountdown == showCountdown;

  @override
  int get hashCode => Object.hash(
    refreshMinutes,
    cardHeight,
    showCounts,
    fullPage,
    themeMode,
    showCountdown,
  );
}
