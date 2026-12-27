import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:settings_ui/settings_ui.dart';

import '../view_settings.dart';
import 'toast.dart';

/// Settings, laid out like Sirius' setting page (settings_ui, macOS style).
/// Changes apply and save as soon as they are made.
class SettingsPage extends StatefulWidget {
  const SettingsPage({super.key, required this.settings});

  final ValueNotifier<ViewSettings> settings;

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

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Setting')),
      body: ValueListenableBuilder(
        valueListenable: widget.settings,
        builder: (context, value, _) => SettingsList(
          platform: DevicePlatform.macOS,
          sections: [
            SettingsSection(
              title: const Text('Refresh'),
              tiles: [
                SettingsTile(
                  key: const ValueKey('setting-refresh'),
                  leading: const Icon(Icons.update),
                  title: const Text('Refresh Time'),
                  trailing: Text(
                    ViewSettings.refreshLabel(value.refreshMinutes),
                  ),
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
                        ((ViewSettings.maxCardHeight -
                                    ViewSettings.minCardHeight) /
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
                      value.copyWith(
                        cardHeight: ViewSettings.defaultCardHeight,
                      ),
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
        ),
      ),
    );
  }
}
