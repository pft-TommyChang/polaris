import 'dart:io';

import 'package:flutter/material.dart' show ThemeMode;
import 'package:flutter_test/flutter_test.dart';
import 'package:polaris/github_issues.dart';
import 'package:polaris/view_settings.dart';
import 'package:polaris/watch_store.dart';

void main() {
  test('remembers hidden statuses across launches', () async {
    final directory = await Directory.systemTemp.createTemp('polaris-test-');
    addTearDown(() => directory.delete(recursive: true));
    final file = File('${directory.path}/watches.json');

    expect(await WatchStore(file).loadHiddenStatuses(), isNull);
    await WatchStore(file).saveHiddenStatuses({'In review', ''});
    expect(await WatchStore(file).loadHiddenStatuses(), {'In review', ''});
    expect(await WatchStore(file).load(), isEmpty);
  });

  test(
    'saves repo and tags across launches, including an empty configuration',
    () async {
      final directory = await Directory.systemTemp.createTemp('polaris-test-');
      addTearDown(() => directory.delete(recursive: true));
      final file = File('${directory.path}/watches.json');
      final store = WatchStore(file);

      expect(await store.load(), isEmpty);

      const custom = [
        IssueWatch.tagged('example/repo'),
        IssueWatch.tagged('example/another', {'bug', ''}),
        // Duplicates are kept: each is its own card.
        IssueWatch.tagged('example/repo'),
      ];
      await store.save(custom);
      final loaded = await WatchStore(file).load();
      expect(loaded, custom);
      expect(loaded[1].labels, {'bug', ''});

      await store.save([]);
      expect(await WatchStore(file).load(), isEmpty);
    },
  );

  test('merges older assignee / status watches into one per repo', () async {
    final directory = await Directory.systemTemp.createTemp('polaris-test-');
    addTearDown(() => directory.delete(recursive: true));
    final file = File('${directory.path}/watches.json');
    await file.writeAsString('''[
      {"repository": "example/a", "assignee": "alice", "status": "Todo"},
      {"repository": "example/b"},
      {"repository": "Example/A", "assignee": "bob"}
    ]''');

    expect(await WatchStore(file).load(), [
      const IssueWatch.tagged('example/a'),
      const IssueWatch.tagged('example/b'),
    ]);
  });

  test('remembers Settings choices next to the status filter', () async {
    final directory = await Directory.systemTemp.createTemp('polaris-test-');
    addTearDown(() => directory.delete(recursive: true));
    final file = File('${directory.path}/watches.json');

    expect(await WatchStore(file).loadViewSettings(), const ViewSettings());
    await WatchStore(file).saveHiddenStatuses({'Backlog'});
    const chosen = ViewSettings(
      refreshMinutes: 0,
      cardHeight: 300,
      showCounts: true,
      themeMode: ThemeMode.dark,
      showCountdown: true,
    );
    await WatchStore(file).saveViewSettings(chosen);

    expect(await WatchStore(file).loadViewSettings(), chosen);
    expect(chosen.refreshInterval, isNull);
    expect(await WatchStore(file).loadHiddenStatuses(), {'Backlog'});
  });
}
