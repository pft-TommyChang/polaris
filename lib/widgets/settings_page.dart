import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:settings_ui/settings_ui.dart';

import '../issue_monitor.dart';
import '../view_settings.dart';
import 'status_style.dart';
import 'toast.dart';

/// Settings, laid out like Sirius' setting page (settings_ui, macOS style).
/// Changes apply and save as soon as they are made.
class SettingsPage extends StatefulWidget {
  const SettingsPage({
    super.key,
    required this.settings,
    this.monitor,
    this.statusFilter,
  });

  final ValueNotifier<ViewSettings> settings;

  /// With [statusFilter]: the Status section lists the monitor's statuses.
  final IssueMonitor? monitor;
  final StatusFilter? statusFilter;

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  // "1.0.0 (1)" like Sirius' About → Version; a dash if it can't be read.
  late final Future<String> _version = PackageInfo.fromPlatform().then(
    (info) => '${info.version} (${info.buildNumber})',
    onError: (Object _) => '—',
  );

  void _update(ViewSettings next) => widget.settings.value = next;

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

  /// Which statuses the cards show (was the toolbar filter).
  SettingsSection _statusSection(IssueMonitor monitor, StatusFilter filter) {
    // Every project status, in GitHub's order, then any others found.
    // A repo's own spelling ("In Progress") wins so the filter matches it.
    final found = monitor.statuses;
    String? spelled(String name) =>
        found.where((s) => s.toLowerCase() == name.toLowerCase()).firstOrNull;
    final statuses = {
      for (final name in projectStatuses) spelled(name) ?? name,
      ...found.where((s) => s.isNotEmpty),
      if (found.contains('')) '',
    };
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
        // One tap to each team's usual statuses; the current one is filled.
        SettingsTile(
          key: const ValueKey('setting-status-presets'),
          leading: const Icon(Icons.groups_outlined),
          title: const Text('Preset'),
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final MapEntry(key: team, value: shown)
                  in StatusFilter.presets.entries) ...[
                const SizedBox(width: 6),
                _PresetButton(
                  key: ValueKey('status-preset-$team'),
                  label: team,
                  selected: filter.showsOnly(shown, statuses),
                  onPressed: () => filter.apply(shown, statuses),
                ),
              ],
            ],
          ),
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
        title: const Text('Refresh'),
        tiles: [
          SettingsTile(
            key: const ValueKey('setting-refresh'),
            leading: const Icon(Icons.update),
            title: const Text('Refresh Time'),
            trailing: Text(ViewSettings.refreshLabel(value.refreshMinutes)),
            onPressed: (context) => _chooseRefresh(context, value),
          ),
          SettingsTile.switchTile(
            key: const ValueKey('setting-countdown'),
            leading: const Icon(Icons.timer_outlined),
            title: const Text('Countdown'),
            description: const Text('Time to the next refresh in the toolbar'),
            initialValue: value.showCountdown,
            onToggle: (show) => _update(value.copyWith(showCountdown: show)),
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
        ],
      ),
    ],
  );
}

/// RD / QA preset: filled while its statuses are exactly the shown ones.
class _PresetButton extends StatelessWidget {
  const _PresetButton({
    super.key,
    required this.label,
    required this.selected,
    required this.onPressed,
  });

  final String label;
  final bool selected;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    const style = ButtonStyle(
      visualDensity: VisualDensity.compact,
      minimumSize: WidgetStatePropertyAll(Size(56, 30)),
      padding: WidgetStatePropertyAll(EdgeInsets.symmetric(horizontal: 12)),
    );
    final child = Text(label);
    return selected
        ? FilledButton.icon(
            style: style,
            onPressed: onPressed,
            icon: const Icon(Icons.check, size: 16),
            label: child,
          )
        : OutlinedButton(style: style, onPressed: onPressed, child: child);
  }
}
