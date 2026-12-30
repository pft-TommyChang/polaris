import 'dart:async';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:settings_ui/settings_ui.dart';

import '../github_issues.dart';
import '../issue_monitor.dart';
import '../native_window.dart';
import '../updater.dart';
import '../view_settings.dart';
import '../work_kind.dart';
import 'github_link.dart';
import 'status_style.dart';
import 'toast.dart';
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

  /// Asks GitHub for Polaris' latest release and says whether it's newer,
  /// with a way to its release page either way.
  Future<void> _checkForUpdates(GitHubIssues github) async {
    setState(() => _checking = true);
    String title;
    String message;
    Uri page = Uri.https('github.com', '/$polarisRepository/releases');
    var newer = false;
    GitHubRelease? release;
    try {
      final (current, latest) = await (
        _info.then((info) => info.version),
        github.latestRelease(polarisRepository),
      ).wait;
      release = latest;
      page = latest.url;
      newer = compareVersions(latest.version, current) > 0;
      title = newer ? 'Polaris ${latest.version} is available' : 'Up to date';
      message = newer
          ? 'You have $current. Install it now: Polaris restarts with the '
                'new version, without the "unidentified developer" warning.'
          : 'Polaris $current is the latest version.';
    } on ParallelWaitError<(String?, GitHubRelease?), dynamic> catch (error) {
      title = "Couldn't check for updates";
      message = switch (error.errors) {
        (_, final GitHubFailure failure) => failure.summary,
        _ => 'Unknown error',
      };
    }
    if (!mounted) return;
    setState(() => _checking = false);
    await showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        content: Text(message),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text(newer ? 'Later' : 'OK'),
          ),
          if (newer) ...[
            TextButton(
              key: const ValueKey('update-open-release'),
              onPressed: () {
                Navigator.pop(context);
                openGitHubLink(this.context, github, page);
              },
              child: const Text('Release notes'),
            ),
            FilledButton(
              key: const ValueKey('update-install'),
              onPressed: () {
                Navigator.pop(context);
                _install(github, release!);
              },
              child: const Text('Install update'),
            ),
          ] else
            FilledButton(
              key: const ValueKey('update-open-release'),
              onPressed: () {
                Navigator.pop(context);
                openGitHubLink(this.context, github, page);
              },
              child: const Text('Open releases'),
            ),
        ],
      ),
    );
  }

  /// Install update: downloads and swaps in [release] while a dialog says
  /// so, then restarts Polaris. On failure, says why and offers the
  /// release page instead.
  Future<void> _install(GitHubIssues github, GitHubRelease release) async {
    final navigator = Navigator.of(context);
    unawaited(
      showDialog<void>(
        context: context,
        barrierDismissible: false,
        builder: (context) => PopScope(
          canPop: false,
          child: AlertDialog(
            key: const ValueKey('update-installing'),
            content: Row(
              children: [
                const SizedBox.square(
                  dimension: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
                const SizedBox(width: 16),
                Expanded(child: Text('Installing Polaris ${release.version}…')),
              ],
            ),
          ),
        ),
      ),
    );
    String? error;
    try {
      await github.installRelease(release);
    } on UpdateFailure catch (failure) {
      error = failure.message;
    } on GitHubFailure catch (failure) {
      error = failure.message;
    } on Exception catch (failure) {
      error = '$failure';
    }
    if (error == null) {
      // Normally doesn't return: Polaris quits and the new one opens.
      await github.relaunch();
      navigator.pop();
      return;
    }
    navigator.pop();
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text("Couldn't install the update"),
        content: Text(error!),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('OK'),
          ),
          FilledButton(
            onPressed: () {
              Navigator.pop(context);
              openGitHubLink(this.context, github, release.url);
            },
            child: const Text('Open release page'),
          ),
        ],
      ),
    );
  }

  void _update(ViewSettings next) => widget.settings.value = next;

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
        await showDialog<void>(
          context: context,
          builder: (context) => AlertDialog(
            title: const Text('Notifications are off'),
            content: const Text(
              'macOS is blocking Polaris\' notifications. Allow them in '
              'System Settings → Notifications → Polaris.',
            ),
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
      case NotificationResult.failed:
        showToast(context, "Couldn't send a notification");
    }
  }

  /// Setting → Notifications, one section: the main switch, one switch per
  /// red dot (personal ones, then repo ones), and Send Test.
  SettingsSection _notificationSection(
    BuildContext context,
    ViewSettings value,
  ) {
    final theme = Theme.of(context);
    // The detail under the name, inside the title: a tile's description
    // would split the section into separate cards.
    Widget titled(String title, String detail) => Column(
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
    SettingsTile kindTile(NotifyKind kind) => SettingsTile.switchTile(
      key: ValueKey('setting-notify-${kind.name}'),
      enabled: value.notificationsOn,
      leading: switch (kind.work) {
        final work? => WorkIcon(
          work,
          color: WorkCounters.colorOf(work, theme.brightness),
          size: 18,
        ),
        null => const Icon(Icons.fiber_new_outlined, color: Color(0xffff3b30)),
      },
      title: titled(
        kind.title,
        '${kind.personal ? 'Personal' : 'Repo'} · ${kind.description}',
      ),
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
    return SettingsSection(
      title: const Text('Notifications'),
      tiles: [
        SettingsTile.switchTile(
          key: const ValueKey('setting-notifications'),
          leading: const Icon(Icons.notifications_outlined),
          title: titled('Notifications', 'Notify me when a red dot lights up'),
          initialValue: value.notificationsOn,
          onToggle: (on) => _update(value.copyWith(notificationsOn: on)),
        ),
        for (final kind in NotifyKind.values)
          if (kind.personal) kindTile(kind),
        for (final kind in NotifyKind.values)
          if (!kind.personal) kindTile(kind),
        SettingsTile(
          key: const ValueKey('setting-notification-test'),
          leading: const Icon(Icons.notification_add_outlined),
          title: const Text('Send Test Notification'),
          trailing: _testing
              ? const SizedBox.square(
                  dimension: 14,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : null,
          onPressed: _testing ? null : (_) => _sendTestNotification(),
        ),
      ],
    );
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
            title: Text.rich(
              TextSpan(
                text: status.isEmpty ? 'No status' : status,
                children: [
                  TextSpan(
                    text: '  ${monitor.countFor(status) ?? 0}',
                    style: const TextStyle(color: Colors.grey),
                  ),
                ],
              ),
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
        title: const Text('Appearance'),
        tiles: [
          SettingsTile(
            key: const ValueKey('setting-theme'),
            leading: const Icon(Icons.contrast),
            title: const Text('Theme'),
            trailing: Text(ViewSettings.themeLabel(value.themeMode)),
            onPressed: (context) => _chooseTheme(context, value),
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
          for (final kind in WorkKind.values)
            SettingsTile.switchTile(
              key: ValueKey('setting-menu-bar-${kind.name}'),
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
            key: const ValueKey('setting-menu-bar-compact'),
            leading: const Icon(Icons.compress),
            // Detail inside the title, like the counters above.
            title: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('Compact'),
                Text(
                  'Only counts above 0; a star when all are 0',
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
            initialValue: value.menuBarCompact,
            onToggle: (compact) =>
                _update(value.copyWith(menuBarCompact: compact)),
          ),
          SettingsTile(
            key: const ValueKey('setting-menu-bar-spacing-tile'),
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
                    onChanged: (spacing) =>
                        _update(value.copyWith(menuBarSpacing: spacing)),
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
        title: const Text('Refresh'),
        tiles: [
          SettingsTile(
            key: const ValueKey('setting-refresh'),
            leading: const Icon(Icons.update),
            title: const Text('Refresh Time'),
            trailing: Text(ViewSettings.refreshLabel(value.refreshMinutes)),
            onPressed: (context) => _chooseRefresh(context, value),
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
        title: const Text('Layout'),
        tiles: [
          SettingsTile.switchTile(
            key: const ValueKey('setting-full-page'),
            leading: const Icon(Icons.fullscreen),
            title: const Text('Full Page'),
            description: const Text('One card per page; ← / → to flip'),
            initialValue: value.fullPage,
            onToggle: (full) => _update(value.copyWith(fullPage: full)),
          ),
        ],
      ),
      SettingsSection(
        title: const Text('Chart'),
        tiles: [
          SettingsTile.switchTile(
            key: const ValueKey('setting-count'),
            leading: const Icon(Icons.numbers),
            title: const Text('Count'),
            description: const Text('Show numbers on the chart'),
            initialValue: value.showCounts,
            onToggle: (show) => _update(value.copyWith(showCounts: show)),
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
      _notificationSection(context, value),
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
        ],
      ),
    ],
  );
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
