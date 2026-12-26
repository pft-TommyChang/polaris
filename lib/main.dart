import 'dart:io';

import 'package:flutter/material.dart';

import 'github_issues.dart';
import 'issue_monitor.dart';
import 'watch_store.dart';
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

  runApp(
    PolarisApp(
      github: github,
      store: store,
      monitor: IssueMonitor(openIssues: github.openIssues, watches: watches),
    ),
  );
}

class PolarisApp extends StatefulWidget {
  const PolarisApp({
    super.key,
    required this.github,
    required this.store,
    required this.monitor,
  });

  final GitHubIssues github;
  final WatchStore store;
  final IssueMonitor monitor;

  @override
  State<PolarisApp> createState() => _PolarisAppState();
}

class _PolarisAppState extends State<PolarisApp> {
  @override
  void initState() {
    super.initState();
    widget.monitor.start();
  }

  @override
  void dispose() {
    widget.monitor.dispose();
    super.dispose();
  }

  ThemeData _theme(Brightness brightness) {
    final dark = brightness == Brightness.dark;
    final background = dark ? const Color(0xff2b2b2b) : const Color(0xffedf2f8);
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
    return MaterialApp(
      title: 'Polaris',
      debugShowCheckedModeBanner: false,
      theme: _theme(Brightness.light),
      darkTheme: _theme(Brightness.dark),
      home: Dashboard(
        monitor: widget.monitor,
        github: widget.github,
        store: widget.store,
      ),
    );
  }
}
