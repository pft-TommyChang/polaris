import 'dart:io';

import 'package:flutter/material.dart';

import 'github_issues.dart';
import 'issue_monitor.dart';
import 'native_window.dart';
import 'view_settings.dart';
import 'watch_store.dart';
import 'widgets/context_menu.dart';
import 'widgets/dashboard.dart';

Future<void> main() async {
  const github = GitHubIssues();
  final home = Platform.environment['HOME']!;
  final store = WatchStore(
    File(
      '$home/Library/Application Support/com.perfectcorp.polaris/watches.json',
    ),
  );
  final watches = await store.load();
  final hiddenStatuses = await store.loadHiddenStatuses();
  final settings = await store.loadViewSettings();

  runApp(
    PolarisApp(
      github: github,
      store: store,
      hiddenStatuses: hiddenStatuses,
      settings: settings,
      monitor: IssueMonitor(
        openIssues: github.openIssues,
        watches: watches,
        interval: settings.refreshInterval,
      ),
    ),
  );
}

class PolarisApp extends StatefulWidget {
  const PolarisApp({
    super.key,
    required this.github,
    required this.store,
    required this.monitor,
    this.hiddenStatuses = const {},
    this.settings = const ViewSettings(),
    this.contextMenu = const NativeContextMenu(),
  });

  final GitHubIssues github;
  final WatchStore store;
  final IssueMonitor monitor;

  /// Saved hidden statuses; null = never chosen (every status shows).
  final Set<String>? hiddenStatuses;

  /// Settings page choices as loaded at launch.
  final ViewSettings settings;

  /// Right-click menus; tests pass a fake.
  final ContextMenu contextMenu;

  @override
  State<PolarisApp> createState() => _PolarisAppState();
}

class _PolarisAppState extends State<PolarisApp> {
  late final _settings = ValueNotifier(widget.settings);

  @override
  void initState() {
    super.initState();
    _settings.addListener(_applySettings);
    setNativeAppearance(widget.settings.themeMode).ignore();
    setAlwaysOnTop(widget.settings.alwaysOnTop).ignore();
    widget.monitor.start();
  }

  /// Settings take effect and are saved as soon as they change.
  void _applySettings() {
    final settings = _settings.value;
    widget.monitor.interval = settings.refreshInterval;
    setNativeAppearance(settings.themeMode).ignore();
    setAlwaysOnTop(settings.alwaysOnTop).ignore();
    // Best effort: a failed write only loses the change for the next launch.
    widget.store.saveViewSettings(settings).ignore();
  }

  @override
  void dispose() {
    _settings.dispose();
    widget.monitor.dispose();
    super.dispose();
  }

  ThemeData _theme(Brightness brightness) {
    final dark = brightness == Brightness.dark;
    final background = dark ? const Color(0xff1f2a3a) : const Color(0xffedf2f8);
    return ThemeData(
      colorScheme: ColorScheme.fromSeed(
        seedColor: Colors.blue,
        brightness: brightness,
      ),
      scaffoldBackgroundColor: background,
      dividerColor: dark ? Colors.white24 : const Color(0xffcad5e2),
      useMaterial3: true,
    );
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder(
      valueListenable: _settings,
      builder: (context, settings, home) => MaterialApp(
        title: 'Polaris',
        debugShowCheckedModeBanner: false,
        theme: _theme(Brightness.light),
        darkTheme: _theme(Brightness.dark),
        themeMode: settings.themeMode,
        home: home,
      ),
      child: Dashboard(
        monitor: widget.monitor,
        github: widget.github,
        store: widget.store,
        hiddenStatuses: widget.hiddenStatuses,
        settings: _settings,
        contextMenu: widget.contextMenu,
      ),
    );
  }
}
