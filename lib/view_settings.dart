import 'package:flutter/foundation.dart' show listEquals, mapEquals, setEquals;
import 'package:flutter/material.dart' show ThemeMode;

import 'notify_kind.dart';
import 'work_kind.dart';

export 'notify_kind.dart';

/// Who's who on GitHub (Setting → Teams): each role is one or more teams,
/// given as "org/team-slug".
enum TeamRole {
  rd(
    'RD',
    footerStatuses: {'in review', 'backlog'},
    [
      'perfect-corp/app-ap',
      'perfect-corp/app-ai',
      'perfect-corp/ai-at',
      'perfect-corp/mt',
      'perfect-corp/server',
    ],
  ),
  pm('PM', footerStatuses: {'in review', 'backlog'}, ['perfect-corp/pm']),
  qa('QA', footerStatuses: {'todo', 'in progress'}, ['perfect-corp/qa']);

  const TeamRole(this.label, this.defaultTeams, {required this.footerStatuses});

  final String label;
  final List<String> defaultTeams;

  /// With this role picked, the status tags a card's footer lists
  /// (lowercase), after S1 / S2 / S3; All lists every status. Only what's
  /// shown: the counts don't change.
  final Set<String> footerStatuses;

  /// Teams from free text: separated by commas, spaces or new lines.
  static List<String> parse(String text) => [
    ...{
      for (final team in text.split(RegExp(r'[\s,]+')))
        if (team.isNotEmpty) team,
    },
  ];
}

/// Setting → Menu Bar's mode: [off] hides Polaris' menu bar item; [simple]
/// shows only the counters above 0 (Polaris' star when they're all 0);
/// [full] every picked counter, 0 too.
enum MenuBarMode {
  off('Off'),
  simple('Simple'),
  full('Full');

  const MenuBarMode(this.label);

  final String label;
}

/// Display preferences from the Settings page, saved in `view.json`.
class ViewSettings {
  const ViewSettings({
    this.refreshMinutes = defaultRefreshMinutes,
    this.cardHeight = defaultCardHeight,
    this.showCounts = true,
    this.groupByLabel = false,
    this.themeMode = ThemeMode.system,
    this.teams = const {},
    this.role,
    this.menuBar = defaultMenuBar,
    this.menuBarSpacing = defaultMenuBarSpacing,
    this.menuBarMode = MenuBarMode.simple,
    this.menuBarMentions = true,
    this.alwaysOnTop = false,
    this.notificationsOn = true,
    this.notify = defaultNotify,
    this.autoUpdate = true,
    this.skippedVersion,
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
    showCounts: json['showCounts'] != false,
    groupByLabel: json['groupByLabel'] == true,
    themeMode: ThemeMode.values.asNameMap()[json['theme']] ?? ThemeMode.system,
    teams: {for (final role in TeamRole.values) role: ?_savedTeams(json, role)},
    role: TeamRole.values.asNameMap()[json['role']],
    menuBar: switch (json['menuBar']) {
      final List<dynamic> names => {
        for (final name in names) ?WorkKind.values.asNameMap()[name],
      },
      _ => defaultMenuBar,
    },
    menuBarSpacing: switch (json['menuBarSpacing']) {
      final num spacing => spacing.toDouble().clamp(0, maxMenuBarSpacing),
      _ => defaultMenuBarSpacing,
    },
    menuBarMode:
        MenuBarMode.values.asNameMap()[json['menuBarMode']] ??
        // Saved before the modes: Compact off was Full.
        (json['menuBarCompact'] == false
            ? MenuBarMode.full
            : MenuBarMode.simple),
    menuBarMentions: json['menuBarMentions'] != false,
    alwaysOnTop: json['alwaysOnTop'] == true,
    notificationsOn: json['notificationsOn'] != false,
    notify: switch (json['notify']) {
      final List<dynamic> names => {
        for (final name in names) ?NotifyKind.values.asNameMap()[name],
        // Saved before Mentions existed: on, like a fresh install. Saves
        // since carry notifyMentions (or the old teamMentions).
        if (!json.containsKey('notifyMentions') &&
            !json.containsKey('teamMentions'))
          NotifyKind.mentions,
      },
      _ => defaultNotify,
    },
    autoUpdate: json['autoUpdate'] != false,
    skippedVersion: switch (json['skippedVersion']) {
      final String version when version.isNotEmpty => version,
      _ => null,
    },
  );

  /// [role]'s saved teams, or null to use its defaults.
  static List<String>? _savedTeams(Map<String, dynamic> json, TeamRole role) {
    final teams = switch (json['teams']?[role.name]) {
      final List<dynamic> list => [
        for (final team in list)
          if (team is String && team.trim().isNotEmpty) team.trim(),
      ],
      // Saved before roles existed: a single QA team.
      _ when role == TeamRole.qa => switch (json['qaTeam']) {
        final String team => TeamRole.parse(team),
        _ => const <String>[],
      },
      _ => const <String>[],
    };
    return teams.isEmpty || listEquals(teams, role.defaultTeams) ? null : teams;
  }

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

  /// The toolbar's bar toggle: each card's bars are its issues' labels
  /// instead of their assignees.
  final bool groupByLabel;

  /// Light, dark, or following macOS (Settings → Appearance).
  final ThemeMode themeMode;

  /// Teams per role, only where they differ from the defaults; read them
  /// through [teamsFor].
  final Map<TeamRole, List<String>> teams;

  /// The toolbar's role filter: cards count issues assigned to someone in
  /// this role's teams; null shows everyone (All).
  final TeamRole? role;

  /// Work counters shown in the toolbar and the macOS menu bar (Setting →
  /// Menu Bar; the menu bar's menu lists all of them); none hides Polaris'
  /// menu bar item.
  final Set<WorkKind> menuBar;

  static const defaultMenuBar = {WorkKind.assignedIssues, WorkKind.actionPrs};

  /// Points between two counters in the menu bar (Setting → Menu Bar).
  final double menuBarSpacing;

  static const defaultMenuBarSpacing = 6.0;
  static const maxMenuBarSpacing = 20.0;

  /// Setting → Menu Bar's Off / Simple (the default) / Full.
  final MenuBarMode menuBarMode;

  /// Setting → Menu Bar → Mentions (the default): an @ and the unread
  /// mentions' count in the toolbar and the menu bar, like the counters
  /// (Simple, menu bar only: above 0).
  final bool menuBarMentions;

  /// The window floats above other apps' windows (Setting, a card's
  /// right-click menu, or the menu bar item's menu).
  final bool alwaysOnTop;

  /// Setting → Notifications' main switch: off, nothing posts and the Dock
  /// icon has no red number (Send Test and Show Test Badge still work).
  final bool notificationsOn;

  /// Which red dots post a notification and count in the Dock icon's red
  /// number (Setting → Notifications), when [notificationsOn].
  final Set<NotifyKind> notify;

  /// The personal ones (see [NotifyKind.defaults]).
  static const defaultNotify = {
    NotifyKind.assignedIssues,
    NotifyKind.actionPrs,
    NotifyKind.mentions,
  };

  /// What the Dock icon's red number counts: new items not seen yet, of
  /// the kinds that notify; none (or notifications off), no badge.
  Set<NotifyKind> get badge => notificationsOn ? notify : const {};

  /// Setting → About → Auto Update (the default): checks for a newer
  /// release shortly after launch and daily, and asks to install it.
  final bool autoUpdate;

  /// The release the update prompt's Skip This Version passed over: the
  /// automatic check stays quiet about it (Check for updates still shows
  /// it), and speaks up again for any newer one.
  final String? skippedVersion;

  /// Whether [kind] posts a notification now.
  bool notifies(NotifyKind kind) => notificationsOn && notify.contains(kind);

  /// [role]'s teams: as set in Setting → Teams, or its defaults.
  List<String> teamsFor(TeamRole role) => teams[role] ?? role.defaultTeams;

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
    bool? groupByLabel,
    ThemeMode? themeMode,
    Map<TeamRole, List<String>>? teams,
    TeamRole? Function()? role,
    Set<WorkKind>? menuBar,
    double? menuBarSpacing,
    MenuBarMode? menuBarMode,
    bool? menuBarMentions,
    bool? alwaysOnTop,
    bool? notificationsOn,
    Set<NotifyKind>? notify,
    bool? autoUpdate,
    String? Function()? skippedVersion,
  }) => ViewSettings(
    refreshMinutes: refreshMinutes ?? this.refreshMinutes,
    cardHeight: cardHeight ?? this.cardHeight,
    showCounts: showCounts ?? this.showCounts,
    groupByLabel: groupByLabel ?? this.groupByLabel,
    themeMode: themeMode ?? this.themeMode,
    teams: teams ?? this.teams,
    role: role == null ? this.role : role(),
    menuBar: menuBar ?? this.menuBar,
    menuBarSpacing: menuBarSpacing ?? this.menuBarSpacing,
    menuBarMode: menuBarMode ?? this.menuBarMode,
    menuBarMentions: menuBarMentions ?? this.menuBarMentions,
    alwaysOnTop: alwaysOnTop ?? this.alwaysOnTop,
    notificationsOn: notificationsOn ?? this.notificationsOn,
    notify: notify ?? this.notify,
    autoUpdate: autoUpdate ?? this.autoUpdate,
    skippedVersion: skippedVersion == null
        ? this.skippedVersion
        : skippedVersion(),
  );

  /// Sets [role]'s teams; the defaults (or nothing) clear the override.
  ViewSettings withTeams(TeamRole role, List<String> list) => copyWith(
    teams: {
      for (final other in TeamRole.values)
        if (other == role
            ? list.isNotEmpty && !listEquals(list, role.defaultTeams)
            : teams.containsKey(other))
          other: other == role ? list : teams[other]!,
    },
  );

  Map<String, Object> toJson() => {
    'refreshMinutes': refreshMinutes,
    'cardHeight': cardHeight,
    'showCounts': showCounts,
    'groupByLabel': groupByLabel,
    'theme': themeMode.name,
    'teams': {
      for (final MapEntry(:key, :value) in teams.entries) key.name: value,
    },
    'role': ?role?.name,
    'menuBar': [
      for (final kind in WorkKind.values)
        if (menuBar.contains(kind)) kind.name,
    ],
    'menuBarSpacing': menuBarSpacing,
    'menuBarMode': menuBarMode.name,
    'menuBarMentions': menuBarMentions,
    'alwaysOnTop': alwaysOnTop,
    'notificationsOn': notificationsOn,
    'notify': [
      for (final kind in NotifyKind.values)
        if (notify.contains(kind)) kind.name,
    ],
    // Marks a save that knows Mentions (see fromJson's notify).
    'notifyMentions': true,
    'autoUpdate': autoUpdate,
    'skippedVersion': ?skippedVersion,
  };

  @override
  bool operator ==(Object other) =>
      other is ViewSettings &&
      other.refreshMinutes == refreshMinutes &&
      other.cardHeight == cardHeight &&
      other.showCounts == showCounts &&
      other.groupByLabel == groupByLabel &&
      other.themeMode == themeMode &&
      mapEquals(_teamsKey, other._teamsKey) &&
      other.role == role &&
      setEquals(other.menuBar, menuBar) &&
      other.menuBarSpacing == menuBarSpacing &&
      other.menuBarMode == menuBarMode &&
      other.menuBarMentions == menuBarMentions &&
      other.alwaysOnTop == alwaysOnTop &&
      other.notificationsOn == notificationsOn &&
      setEquals(other.notify, notify) &&
      other.autoUpdate == autoUpdate &&
      other.skippedVersion == skippedVersion;

  /// [teams] in a form that compares by value.
  Map<TeamRole, String> get _teamsKey => {
    for (final MapEntry(:key, :value) in teams.entries) key: value.join(','),
  };

  @override
  int get hashCode => Object.hash(
    refreshMinutes,
    cardHeight,
    showCounts,
    groupByLabel,
    themeMode,
    Object.hashAllUnordered(
      _teamsKey.entries.map((e) => '${e.key}=${e.value}'),
    ),
    role,
    Object.hashAllUnordered(menuBar),
    menuBarSpacing,
    menuBarMode,
    menuBarMentions,
    alwaysOnTop,
    notificationsOn,
    Object.hashAllUnordered(notify),
    autoUpdate,
    skippedVersion,
  );
}
