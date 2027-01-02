import 'dart:io';

import 'package:flutter/material.dart' show ThemeMode;
import 'package:flutter_test/flutter_test.dart';
import 'package:polaris/github_issues.dart';
import 'package:polaris/view_settings.dart';
import 'package:polaris/watch_store.dart';
import 'package:polaris/work_kind.dart';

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
    // Role defaults.
    const defaults = ViewSettings();
    expect(defaults.teamsFor(TeamRole.rd), [
      'perfect-corp/app-ap',
      'perfect-corp/app-ai',
      'perfect-corp/ai-at',
      'perfect-corp/mt',
      'perfect-corp/server',
    ]);
    expect(defaults.teamsFor(TeamRole.pm), ['perfect-corp/pm']);
    expect(defaults.teamsFor(TeamRole.qa), ['perfect-corp/qa']);
    // Menu bar: the first two work counters.
    expect(defaults.menuBar, {WorkKind.assignedIssues, WorkKind.actionPrs});
    // Chart Counts: on.
    expect(defaults.showCounts, isTrue);
    expect(ViewSettings.fromJson(const {}).showCounts, isTrue);
    // Notifications: on, for the personal red dots only.
    expect(defaults.notificationsOn, isTrue);
    expect(defaults.notify, {
      NotifyKind.assignedIssues,
      NotifyKind.actionPrs,
      NotifyKind.mentions,
    });
    expect(defaults.notifies(NotifyKind.newIssues), isFalse);
    expect(
      defaults.copyWith(notificationsOn: false).notifies(NotifyKind.actionPrs),
      isFalse,
    );
    await WatchStore(file).saveHiddenStatuses({'Backlog'});
    final chosen = const ViewSettings(
      refreshMinutes: 0,
      cardHeight: 300,
      showCounts: false,
      themeMode: ThemeMode.dark,
      menuBar: {WorkKind.createdPrs},
      menuBarSpacing: 12,
      notificationsOn: false,
      notify: {NotifyKind.newIssues},
    ).withTeams(TeamRole.qa, ['example/testers', 'example/more']);
    await WatchStore(file).saveViewSettings(chosen);

    final loaded = await WatchStore(file).loadViewSettings();
    expect(loaded, chosen);
    expect(loaded.teamsFor(TeamRole.qa), ['example/testers', 'example/more']);
    expect(loaded.teamsFor(TeamRole.rd), TeamRole.rd.defaultTeams);
    expect(chosen.refreshInterval, isNull);
    expect(await WatchStore(file).loadHiddenStatuses(), {'Backlog'});

    // Nothing in the menu bar stays nothing (not the defaults).
    await WatchStore(file).saveViewSettings(chosen.copyWith(menuBar: {}));
    expect((await WatchStore(file).loadViewSettings()).menuBar, isEmpty);
  });

  test('Teams: parsing, defaults and the single QA team saved before', () {
    expect(TeamRole.parse(' a/b,c/d\n\ne/f  a/b '), ['a/b', 'c/d', 'e/f']);
    // Setting a role back to its defaults (or to nothing) clears it.
    const settings = ViewSettings();
    expect(settings.withTeams(TeamRole.pm, ['x/y']).teams, {
      TeamRole.pm: ['x/y'],
    });
    expect(
      settings.withTeams(TeamRole.pm, ['x/y']).withTeams(TeamRole.pm, [
        'perfect-corp/pm',
      ]).teams,
      isEmpty,
    );
    expect(settings.withTeams(TeamRole.pm, []).teams, isEmpty);
    // view.json from before roles: "qaTeam" becomes the QA list.
    final legacy = ViewSettings.fromJson({'qaTeam': 'example/testers'});
    expect(legacy.teamsFor(TeamRole.qa), ['example/testers']);
    expect(legacy.teamsFor(TeamRole.pm), ['perfect-corp/pm']);
  });
}
