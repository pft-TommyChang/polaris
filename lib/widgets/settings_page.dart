import 'dart:async';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:settings_ui/settings_ui.dart';

import '../github_issues.dart';
import '../issue_monitor.dart';
import '../native_window.dart';
import '../view_settings.dart';
import '../work_kind.dart';
import 'status_style.dart';
import 'toast.dart';
import 'update_flow.dart';
import 'work_counters.dart';

/// Settings, laid out like Sirius' setting page (settings_ui, macOS style).
/// Changes apply and save as soon as they are made.
class SettingsPage extends StatefulWidget {
  const SettingsPage({
    super.key,
    required this.settings,
    this.monitor,
    this.statusFilter,
    this.github,
  });

  /// For Check for updates; without it the row isn't shown.
  final GitHubIssues? github;

  final ValueNotifier<ViewSettings> settings;

  /// With [statusFilter]: the Status section lists the monitor's statuses.
  final IssueMonitor? monitor;
  final StatusFilter? statusFilter;

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  late final Future<PackageInfo> _info = PackageInfo.fromPlatform();

  // "1.0.0 (1)" like Sirius' About → Version; a dash if it can't be read.
  late final Future<String> _version = _info.then(
    (info) => '${info.version} (${info.buildNumber})',
    onError: (Object _) => '—',
  );

  bool _checking = false;

  /// Launch at Login, as macOS' login items have it (read each time the
  /// page opens: it can be changed in System Settings too); null hides the
  /// row (before macOS 13, widget tests).
  bool? _launchAtLogin;

  @override
  void initState() {
    super.initState();
    launchAtLogin().then((on) {
      if (mounted) setState(() => _launchAtLogin = on);
    });
  }

  Future<void> _toggleLaunchAtLogin(bool on) async {
    setState(() => _launchAtLogin = on);
    final now = await setLaunchAtLogin(on);
    if (!mounted) return;
    setState(() => _launchAtLogin = now ?? !on);
    if (now == null) {
      showToast(context, "Couldn't change Launch at Login");
    } else if (now != on) {
      showToast(context, 'Allow Polaris in System Settings → Login Items');
    }
  }

  /// Setting → About → Check for updates, with a spinner on the row
  /// while it asks GitHub.
  Future<void> _checkForUpdates(GitHubIssues github) async {
    setState(() => _checking = true);
    await checkForUpdates(
      context,
      github,
      settings: widget.settings,
      onChecked: () {
        if (mounted) setState(() => _checking = false);
      },
    );
    if (mounted && _checking) setState(() => _checking = false);
  }

  void _update(ViewSettings next) => widget.settings.value = next;

  /// Setting → About → Reset to Defaults, after asking: every setting on
  /// this page as on a fresh install, Status showing everything. Left
  /// alone: watches, the toolbar's role, a skipped update, and Launch at
  /// Login (macOS' login items own it).
  Future<void> _resetToDefaults() async {
    final reset = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Reset to Defaults?'),
        content: const Text(
          'Every setting goes back to how it was on install. Watched repos '
          'stay as they are.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            key: const ValueKey('setting-reset-confirm'),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Reset'),
          ),
        ],
      ),
    );
    if (reset != true || !mounted) return;
    final value = widget.settings.value;
    _update(
      ViewSettings(role: value.role, skippedVersion: value.skippedVersion),
    );
    widget.statusFilter?.showAll();
    showToast(context, 'Reset To Default');
  }

  bool _testing = false;

  /// Send Test: posts a notification whatever the switches say; if macOS
  /// won't show Polaris' notifications, says how to allow them.
  Future<void> _sendTestNotification() async {
    setState(() => _testing = true);
    final result = await postNotification(
      title: 'Polaris',
      subtitle: 'Test notification',
      body: 'Notifications are working. New red dots will show up like this.',
    );
    if (!mounted) return;
    setState(() => _testing = false);
    switch (result) {
      case NotificationResult.posted:
        showToast(context, 'Test notification sent');
      case NotificationResult.denied:
        await _showBlocked(
          title: 'Notifications are off',
          message:
              'macOS is blocking Polaris\' notifications. Allow them in '
              'System Settings → Notifications → Polaris.',
        );
      case NotificationResult.failed:
        showToast(context, "Couldn't send a notification");
    }
  }

  /// Show Test Badge: a sample Dock badge; if macOS hides Polaris' badges,
  /// says how to allow them.
  Future<void> _showTestBadge() async {
    final result = await testDockBadge();
    if (!mounted) return;
    switch (result) {
      case NotificationResult.posted:
        showToast(context, 'Look at the Dock icon');
      case NotificationResult.denied:
        await _showBlocked(
          title: 'Badges are off',
          message:
              'macOS is hiding Polaris\' Dock badge. Turn on Badge '
              'application icon in System Settings → Notifications → '
              'Polaris.',
        );
      case NotificationResult.failed:
        showToast(context, "Couldn't show a badge");
    }
  }

  /// macOS blocks something of Polaris': [message] says where to allow it,
  /// and a button opens System Settings → Notifications there.
  Future<void> _showBlocked({required String title, required String message}) =>
      showDialog<void>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(title),
          content: Text(message),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Cancel'),
            ),
            FilledButton(
              key: const ValueKey('notification-open-settings'),
              onPressed: () {
                Navigator.pop(context);
                openNotificationSettings();
              },
              child: const Text('Open System Settings'),
            ),
          ],
        ),
      );

  /// The detail under the name, inside the title: a tile's description
  /// would split the section into separate cards.
  Widget _titled(BuildContext context, String title, String detail) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(title),
        Text(
          detail,
          style: theme.textTheme.bodySmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
      ],
    );
  }

  /// [kind]'s icon: its counter's, or a red ⊕ for the repo cards' badge;
  /// in an icon-sized box, so every row's text starts at the same place.
  Widget _kindIcon(BuildContext context, NotifyKind kind) => SizedBox.square(
    dimension: 24,
    child: Center(
      child: switch (kind.work) {
        final work? => WorkIcon(
          work,
          color: WorkCounters.colorOf(work, Theme.of(context).brightness),
          size: 20,
        ),
        null when kind == NotifyKind.mentions => Icon(
          Icons.alternate_email,
          size: 20,
          color: WorkCounters.mentionColor(Theme.of(context).brightness),
        ),
        null => const Icon(
          Icons.add_circle_outline,
          size: 20,
          color: Color(0xffff3b30),
        ),
      },
    ),
  );

  /// Setting → Notifications, in sections: the main switch (a macOS
  /// notification and the Dock badge, together); which red dots count,
  /// about me and in watched repos (disabled while it's off); and the
  /// tests, which work whatever the switches say.
  List<SettingsSection> _notificationSections(
    BuildContext context,
    ViewSettings value,
  ) {
    Widget titled(String title, String detail) =>
        _titled(context, title, detail);
    SettingsTile kindTile(NotifyKind kind) => SettingsTile.switchTile(
      key: ValueKey('setting-notify-${kind.name}'),
      enabled: value.notificationsOn,
      leading: _kindIcon(context, kind),
      title: titled(kind.title, kind.description),
      initialValue: value.notify.contains(kind),
      onToggle: (on) => _update(
        value.copyWith(
          notify: {
            for (final other in NotifyKind.values)
              if (other == kind ? on : value.notify.contains(other)) other,
          },
        ),
      ),
    );
    return [
      SettingsSection(
        title: const Text('Notifications'),
        tiles: [
          SettingsTile.switchTile(
            key: const ValueKey('setting-notifications'),
            leading: const Icon(Icons.notifications_outlined),
            title: titled(
              'Notify Me',
              'When a red dot below lights up: a macOS notification, '
                  'and +1 on the Dock icon until I look',
            ),
            initialValue: value.notificationsOn,
            onToggle: (on) => _update(value.copyWith(notificationsOn: on)),
          ),
        ],
      ),
      SettingsSection(
        title: const Text('About Me'),
        tiles: [
          for (final kind in NotifyKind.values)
            if (kind.personal) kindTile(kind),
        ],
      ),
      SettingsSection(
        title: const Text('Watched Repos'),
        tiles: [
          for (final kind in NotifyKind.values)
            if (!kind.personal) kindTile(kind),
        ],
      ),
      SettingsSection(
        title: const Text('Test'),
        tiles: [
          SettingsTile(
            key: const ValueKey('setting-notification-test'),
            leading: const Icon(Icons.notification_add_outlined),
            title: titled(
              'Send Test Notification',
              'Check that macOS lets Polaris notify',
            ),
            trailing: _testing
                ? const SizedBox.square(
                    dimension: 14,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : null,
            onPressed: _testing ? null : (_) => _sendTestNotification(),
          ),
          SettingsTile(
            key: const ValueKey('setting-badge-test'),
            leading: const Icon(Icons.preview_outlined),
            title: titled(
              'Show Test Badge',
              'A sample number on the Dock icon for 5 seconds',
            ),
            onPressed: (_) => _showTestBadge(),
          ),
        ],
      ),
    ];
  }

  Future<void> _chooseRefresh(BuildContext context, ViewSettings value) async {
    final minutes = await showCupertinoModalPopup<int>(
      context: context,
      builder: (context) => CupertinoActionSheet(
        title: const Text('Refresh Time'),
        message: const Text('How often Polaris reloads GitHub issues'),
        actions: [
          for (final choice in ViewSettings.refreshChoices)
            CupertinoActionSheetAction(
              key: ValueKey('refresh-$choice'),
              isDefaultAction: choice == value.refreshMinutes,
              onPressed: () => Navigator.pop(context, choice),
              child: Text(ViewSettings.refreshLabel(choice)),
            ),
        ],
        cancelButton: CupertinoActionSheetAction(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
      ),
    );
    if (minutes != null) _update(value.copyWith(refreshMinutes: minutes));
  }

  Future<void> _chooseTheme(BuildContext context, ViewSettings value) async {
    final mode = await showCupertinoModalPopup<ThemeMode>(
      context: context,
      builder: (context) => CupertinoActionSheet(
        title: const Text('Theme'),
        message: const Text('System follows the macOS appearance'),
        actions: [
          for (final choice in ThemeMode.values)
            CupertinoActionSheetAction(
              key: ValueKey('theme-${choice.name}'),
              isDefaultAction: choice == value.themeMode,
              onPressed: () => Navigator.pop(context, choice),
              child: Text(ViewSettings.themeLabel(choice)),
            ),
        ],
        cancelButton: CupertinoActionSheetAction(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
      ),
    );
    if (mode != null) _update(value.copyWith(themeMode: mode));
  }

  Future<void> _editTeams(
    BuildContext context,
    ViewSettings value,
    TeamRole role,
  ) async {
    final teams = await showDialog<List<String>>(
      context: context,
      builder: (_) => _TeamsDialog(role: role, teams: value.teamsFor(role)),
    );
    if (teams != null) _update(value.withTeams(role, teams));
  }

  /// Which statuses the cards show (was the toolbar filter).
  SettingsSection _statusSection(IssueMonitor monitor, StatusFilter filter) {
    final statuses = StatusFilter.choices(monitor.statuses);
    final hidden = filter.hiddenAmong(statuses);
    return SettingsSection(
      title: const Text('Status'),
      tiles: [
        for (final status in statuses)
          SettingsTile.switchTile(
            key: ValueKey('setting-status-$status'),
            leading: GitHubStatusIcon(status: status, size: 18),
            // A trailing widget would replace the switch; count goes here.
            title: Row(
              children: [
                Flexible(
                  child: Text(
                    status.isEmpty ? 'No status' : status,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                const SizedBox(width: 8),
                _CountBadge(
                  key: ValueKey('setting-status-count-$status'),
                  count: monitor.countFor(status) ?? 0,
                ),
              ],
            ),
            initialValue: !hidden.contains(status),
            onToggle: (_) => filter.toggle(status, statuses),
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Setting')),
      body: ListenableBuilder(
        listenable: Listenable.merge([
          widget.settings,
          widget.monitor,
          widget.statusFilter,
        ]),
        builder: (context, _) => _sections(context, widget.settings.value),
      ),
    );
  }

  Widget _sections(BuildContext context, ViewSettings value) => SettingsList(
    platform: DevicePlatform.macOS,
    // The app's theme, which may differ from macOS' (Appearance).
    brightness: Theme.of(context).brightness,
    sections: [
      SettingsSection(
        title: const Text('General'),
        tiles: [
          SettingsTile(
            key: const ValueKey('setting-theme'),
            leading: const Icon(Icons.contrast),
            title: const Text('Theme'),
            trailing: Text(ViewSettings.themeLabel(value.themeMode)),
            onPressed: (context) => _chooseTheme(context, value),
          ),
          SettingsTile(
            key: const ValueKey('setting-refresh'),
            leading: const Icon(Icons.update),
            title: const Text('Refresh Time'),
            trailing: Text(ViewSettings.refreshLabel(value.refreshMinutes)),
            onPressed: (context) => _chooseRefresh(context, value),
          ),
          SettingsTile.switchTile(
            key: const ValueKey('setting-count'),
            leading: const Icon(Icons.numbers),
            title: const Text('Chart Counts'),
            initialValue: value.showCounts,
            onToggle: (show) => _update(value.copyWith(showCounts: show)),
          ),
          SettingsTile.switchTile(
            key: const ValueKey('setting-always-on-top'),
            leading: const Icon(Icons.picture_in_picture_alt_outlined),
            title: const Text('Always on Top'),
            initialValue: value.alwaysOnTop,
            onToggle: (on) => _update(value.copyWith(alwaysOnTop: on)),
          ),
          if (_launchAtLogin case final launch?)
            SettingsTile.switchTile(
              key: const ValueKey('setting-launch-at-login'),
              leading: const Icon(Icons.login),
              title: const Text('Launch at Login'),
              initialValue: launch,
              onToggle: _toggleLaunchAtLogin,
            ),
        ],
      ),
      if ((widget.monitor, widget.statusFilter) case (
        final monitor?,
        final filter?,
      ))
        _statusSection(monitor, filter),
      SettingsSection(
        title: const Text('Menu Bar'),
        tiles: [
          // Off / Simple / Full; Off hides the item and disables the rest.
          SettingsTile(
            key: const ValueKey('setting-menu-bar-mode'),
            leading: const Icon(Icons.menu_open),
            // No title: the section is already Menu Bar, and the three
            // choices get the row's whole width (a title beside them wraps).
            title: SegmentedButton<MenuBarMode>(
              showSelectedIcon: false,
              expandedInsets: EdgeInsets.zero,
              style: ButtonStyle(
                visualDensity: VisualDensity.compact,
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                padding: const WidgetStatePropertyAll(
                  EdgeInsets.symmetric(horizontal: 8),
                ),
                textStyle: const WidgetStatePropertyAll(
                  TextStyle(fontSize: 12),
                ),
              ),
              segments: [
                for (final mode in MenuBarMode.values)
                  ButtonSegment(
                    value: mode,
                    label: Text(
                      mode.label,
                      key: ValueKey('setting-menu-bar-mode-${mode.name}'),
                    ),
                    tooltip: switch (mode) {
                      MenuBarMode.off => 'No menu bar item',
                      MenuBarMode.simple =>
                        'Only counts above 0; a star when all are 0',
                      MenuBarMode.full => 'Every picked count, 0 too',
                    },
                  ),
              ],
              selected: {value.menuBarMode},
              onSelectionChanged: (picked) =>
                  _update(value.copyWith(menuBarMode: picked.single)),
            ),
          ),
          for (final kind in WorkKind.values)
            SettingsTile.switchTile(
              key: ValueKey('setting-menu-bar-${kind.name}'),
              enabled: value.menuBarMode != MenuBarMode.off,
              leading: WorkIcon(
                kind,
                color: WorkCounters.colorOf(kind, Theme.of(context).brightness),
                size: 18,
              ),
              // The detail under the name, inside the title: a tile's
              // description would split the section into separate cards.
              title: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(kind.shortTitle),
                  Text(
                    kind.description,
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
              initialValue: value.menuBar.contains(kind),
              onToggle: (show) => _update(
                value.copyWith(
                  menuBar: {
                    for (final other in WorkKind.values)
                      if (other == kind ? show : value.menuBar.contains(other))
                        other,
                  },
                ),
              ),
            ),
          SettingsTile.switchTile(
            key: const ValueKey('setting-menu-bar-mentions'),
            enabled: value.menuBarMode != MenuBarMode.off,
            leading: Icon(
              Icons.alternate_email,
              size: 18,
              color: WorkCounters.mentionColor(Theme.of(context).brightness),
            ),
            title: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('Mentions'),
                Text(
                  'Unread @mentions of me',
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
            initialValue: value.menuBarMentions,
            onToggle: (show) => _update(value.copyWith(menuBarMentions: show)),
          ),
          SettingsTile(
            key: const ValueKey('setting-menu-bar-spacing-tile'),
            enabled: value.menuBarMode != MenuBarMode.off,
            leading: const Icon(Icons.space_bar),
            title: Row(
              children: [
                const Text('Spacing'),
                Expanded(
                  child: Slider(
                    key: const ValueKey('setting-menu-bar-spacing'),
                    max: ViewSettings.maxMenuBarSpacing,
                    divisions: ViewSettings.maxMenuBarSpacing.round(),
                    value: value.menuBarSpacing,
                    onChanged: value.menuBarMode != MenuBarMode.off
                        ? (spacing) =>
                              _update(value.copyWith(menuBarSpacing: spacing))
                        : null,
                  ),
                ),
              ],
            ),
            trailing: Text('${value.menuBarSpacing.round()}'),
            // Like Card Height: tapping the row restores the default.
            onPressed: (context) {
              _update(
                value.copyWith(
                  menuBarSpacing: ViewSettings.defaultMenuBarSpacing,
                ),
              );
              showToast(context, 'Reset To Default');
            },
          ),
        ],
      ),
      SettingsSection(
        title: const Text('Card Height'),
        tiles: [
          SettingsTile(
            key: const ValueKey('setting-card-height-tile'),
            title: Slider(
              key: const ValueKey('setting-card-height'),
              min: ViewSettings.minCardHeight,
              max: ViewSettings.maxCardHeight,
              divisions:
                  ((ViewSettings.maxCardHeight - ViewSettings.minCardHeight) /
                          10)
                      .round(),
              value: value.cardHeight,
              onChanged: (height) =>
                  _update(value.copyWith(cardHeight: height)),
            ),
            trailing: Text('${value.cardHeight.round()}'),
            // Like Sirius: tapping the row restores the default.
            onPressed: (context) {
              _update(
                value.copyWith(cardHeight: ViewSettings.defaultCardHeight),
              );
              showToast(context, 'Reset To Default');
            },
          ),
        ],
      ),
      SettingsSection(
        title: const Text('Teams'),
        tiles: [
          for (final role in TeamRole.values)
            SettingsTile(
              key: ValueKey('setting-teams-${role.name}'),
              leading: const Icon(Icons.groups_outlined),
              // Teams listed under the name, inside the title: a tile's
              // description isn't clickable, and several teams don't fit
              // beside the name.
              title: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(role.label),
                  Text(
                    value.teamsFor(role).join('\n'),
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
              onPressed: (context) => _editTeams(context, value, role),
            ),
        ],
      ),
      ..._notificationSections(context, value),
      SettingsSection(
        title: const Text('About'),
        tiles: [
          SettingsTile(
            key: const ValueKey('setting-version'),
            leading: const Icon(Icons.bug_report_outlined),
            title: const Text('Version'),
            trailing: FutureBuilder(
              future: _version,
              builder: (context, snapshot) => Text(snapshot.data ?? '—'),
            ),
          ),
          if (widget.github case final github?)
            SettingsTile(
              key: const ValueKey('setting-check-update'),
              leading: const Icon(Icons.system_update_alt),
              title: const Text('Check for updates'),
              trailing: _checking
                  ? const SizedBox.square(
                      dimension: 14,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : null,
              onPressed: _checking ? null : (_) => _checkForUpdates(github),
            ),
          SettingsTile.switchTile(
            key: const ValueKey('setting-auto-update'),
            leading: const Icon(Icons.update),
            title: const Text('Auto Update'),
            initialValue: value.autoUpdate,
            onToggle: (on) => _update(value.copyWith(autoUpdate: on)),
          ),
          SettingsTile(
            key: const ValueKey('setting-reset'),
            leading: const Icon(Icons.restart_alt),
            title: const Text('Reset to Defaults'),
            onPressed: (_) => _resetToDefaults(),
          ),
        ],
      ),
    ],
  );
}

/// A count on a round gray badge (Setting → Status): a circle for one or
/// two digits, a pill for more.
class _CountBadge extends StatelessWidget {
  const _CountBadge({super.key, required this.count});

  final int count;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    const size = 20.0;
    return Container(
      constraints: const BoxConstraints(minWidth: size, minHeight: size),
      padding: const EdgeInsets.symmetric(horizontal: 6),
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: scheme.onSurface.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(size / 2),
      ),
      child: Text(
        '$count',
        style: TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w500,
          color: scheme.onSurfaceVariant,
          fontFeatures: const [FontFeature.tabularFigures()],
        ),
      ),
    );
  }
}

/// Edits one role's teams in Setting → Teams: one row per team with a
/// remove button, and a field to add more. Pops with the teams, or nothing
/// on Cancel.
class _TeamsDialog extends StatefulWidget {
  const _TeamsDialog({required this.role, required this.teams});

  final TeamRole role;
  final List<String> teams;

  @override
  State<_TeamsDialog> createState() => _TeamsDialogState();
}

class _TeamsDialogState extends State<_TeamsDialog> {
  late final _teams = [...widget.teams];
  final _field = TextEditingController();
  final _focus = FocusNode();
  String? _error;

  static final _format = RegExp(r'^[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+$');

  @override
  void dispose() {
    _field.dispose();
    _focus.dispose();
    super.dispose();
  }

  /// Adds what's typed (several at once work too); false if it isn't
  /// "organization/team".
  bool _add() {
    final typed = TeamRole.parse(_field.text);
    if (typed.isEmpty) return true;
    final bad = typed.where((team) => !_format.hasMatch(team)).firstOrNull;
    if (bad != null) {
      setState(() => _error = '"$bad" isn\'t organization/team');
      return false;
    }
    setState(() {
      for (final team in typed) {
        if (!_teams.contains(team)) _teams.add(team);
      }
      _field.clear();
      _error = null;
    });
    _focus.requestFocus();
    return true;
  }

  void _save() {
    // Something typed but not added yet counts too.
    if (_add()) Navigator.pop(context, [..._teams]);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return AlertDialog(
      title: Text('${widget.role.label} teams'),
      // Sized by its content, so it fits Polaris' narrow window.
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (_teams.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Text(
                'No teams: saving uses the defaults',
                style: TextStyle(color: scheme.onSurfaceVariant),
              ),
            ),
          for (final team in _teams)
            Container(
              key: ValueKey('teams-row-$team'),
              margin: const EdgeInsets.only(bottom: 6),
              padding: const EdgeInsets.only(left: 12),
              decoration: BoxDecoration(
                color: scheme.surfaceContainerHighest,
                borderRadius: BorderRadius.circular(8),
              ),
              child: Row(
                children: [
                  Icon(Icons.groups_outlined, size: 16, color: scheme.primary),
                  const SizedBox(width: 8),
                  Expanded(child: Text(team, overflow: TextOverflow.ellipsis)),
                  IconButton(
                    key: ValueKey('teams-remove-$team'),
                    tooltip: 'Remove',
                    visualDensity: VisualDensity.compact,
                    icon: const Icon(Icons.close, size: 16),
                    onPressed: () => setState(() => _teams.remove(team)),
                  ),
                ],
              ),
            ),
          const SizedBox(height: 4),
          TextField(
            key: const ValueKey('teams-field'),
            controller: _field,
            focusNode: _focus,
            autofocus: true,
            decoration: InputDecoration(
              isDense: true,
              hintText: 'organization/team',
              errorText: _error,
              suffixIcon: IconButton(
                key: const ValueKey('teams-add'),
                tooltip: 'Add team',
                icon: const Icon(Icons.add),
                onPressed: _add,
              ),
            ),
            onChanged: (_) {
              if (_error != null) setState(() => _error = null);
            },
            onSubmitted: (_) => _add(),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => setState(() {
            _teams
              ..clear()
              ..addAll(widget.role.defaultTeams);
            _field.clear();
            _error = null;
          }),
          child: const Text('Default'),
        ),
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          key: const ValueKey('teams-save'),
          onPressed: _save,
          child: const Text('Save'),
        ),
      ],
    );
  }
}
