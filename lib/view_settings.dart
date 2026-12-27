/// Display preferences from the Settings page, saved in `view.json`.
class ViewSettings {
  const ViewSettings({
    this.refreshMinutes = defaultRefreshMinutes,
    this.cardHeight = defaultCardHeight,
    this.showCounts = false,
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
  );

  /// Auto-refresh choices in minutes; 0 turns auto-refresh off.
  static const refreshChoices = [5, 10, 30, 60, 0];
  static const defaultRefreshMinutes = 10;

  /// Same range and default as Sirius' card height setting.
  static const minCardHeight = 180.0;
  static const maxCardHeight = 400.0;
  static const defaultCardHeight = 220.0;

  final int refreshMinutes;
  final double cardHeight;

  /// Numbers inside each bar segment, like Sirius' count option.
  final bool showCounts;

  /// `null` when auto-refresh is off.
  Duration? get refreshInterval =>
      refreshMinutes == 0 ? null : Duration(minutes: refreshMinutes);

  static String refreshLabel(int minutes) =>
      minutes == 0 ? 'Disable' : '${minutes}m';

  ViewSettings copyWith({
    int? refreshMinutes,
    double? cardHeight,
    bool? showCounts,
  }) => ViewSettings(
    refreshMinutes: refreshMinutes ?? this.refreshMinutes,
    cardHeight: cardHeight ?? this.cardHeight,
    showCounts: showCounts ?? this.showCounts,
  );

  Map<String, Object> toJson() => {
    'refreshMinutes': refreshMinutes,
    'cardHeight': cardHeight,
    'showCounts': showCounts,
  };

  @override
  bool operator ==(Object other) =>
      other is ViewSettings &&
      other.refreshMinutes == refreshMinutes &&
      other.cardHeight == cardHeight &&
      other.showCounts == showCounts;

  @override
  int get hashCode => Object.hash(refreshMinutes, cardHeight, showCounts);
}
