import 'dart:async';
import 'dart:io';

import 'package:flutter/cupertino.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:settings_ui/settings_ui.dart';
import 'package:polaris/github_issues.dart';
import 'package:polaris/issue_monitor.dart';
import 'package:polaris/main.dart';
import 'package:polaris/my_work.dart';
import 'package:polaris/updater.dart';
import 'package:polaris/view_settings.dart';
import 'package:polaris/watch_store.dart';
import 'package:polaris/widgets/context_menu.dart';
import 'package:polaris/widgets/refresh_control.dart';
import 'package:polaris/widgets/status_style.dart';

const defaultRepository = 'example/ExampleApp';

void main() {
  testWidgets('refresh ring fills with the time since the last refresh', (
    tester,
  ) async {
    Widget control({Duration? interval, DateTime? due}) => MaterialApp(
      home: Scaffold(
        body: RefreshControl(
          nextAutoRefresh: due,
          interval: interval,
          lastRefresh: DateTime.now(),
          refreshing: false,
          onRefresh: () {},
        ),
      ),
    );
    const tenMinutes = Duration(minutes: 10);
    final ring = find.byType(CircularProgressIndicator);
    double ringValue() => tester.widget<CircularProgressIndicator>(ring).value!;

    // 9:59 of 10 minutes left: just a sliver of the ring.
    await tester.pumpWidget(
      control(
        interval: tenMinutes,
        due: DateTime.now().add(const Duration(minutes: 9, seconds: 59)),
      ),
    );
    expect(ringValue(), lessThan(0.01));
    expect(tester.getSize(ring), const Size.square(26));
    // Just the ring and the button: no time label.
    expect(find.byType(Text), findsNothing);
    expect(find.byIcon(Icons.refresh), findsOneWidget);

    // Half the interval gone: half full.
    await tester.pumpWidget(
      control(
        interval: tenMinutes,
        due: DateTime.now().add(const Duration(minutes: 5)),
      ),
    );
    expect(ringValue(), closeTo(0.5, 0.01));

    // Auto-refresh off: an empty ring.
    await tester.pumpWidget(control());
    expect(ringValue(), 0);
  });

  testWidgets(
    'auto refreshes every ten minutes independently of manual refresh',
    (tester) async {
      var queries = 0;
      final monitor = IssueMonitor(
        watches: [const IssueWatch(defaultRepository)],
        openIssues: (_) async {
          queries++;
          return const IssueSnapshot([]);
        },
      );
      await tester.pumpWidget(
        PolarisApp(
          monitor: monitor,
          github: _GitHubFixture(),
          store: _MemoryStore(),
        ),
      );
      await tester.pumpAndSettle();
      final firstDue = monitor.nextAutoRefresh!;
      expect(queries, 1);

      await tester.pump(const Duration(minutes: 5));
      expect(queries, 1);
      await tester.tap(find.byIcon(Icons.refresh));
      await tester.pumpAndSettle();
      expect(queries, 2);
      expect(monitor.nextAutoRefresh, firstDue);

      await tester.pump(const Duration(minutes: 4, seconds: 58));
      expect(queries, 2);
      await tester.pump(const Duration(seconds: 3));
      expect(queries, 3);
      expect(monitor.nextAutoRefresh!.isAfter(firstDue), isTrue);
    },
  );

  testWidgets(
    'opens members and category pills in GitHub without changing status toggles',
    (tester) async {
      final github = _GitHubFixture();
      final monitor = IssueMonitor(
        watches: [const IssueWatch(defaultRepository)],
        openIssues: (_) async => IssueSnapshot([
          _issue(
            42,
            'Example issue for AliceChen',
            assignees: ['AliceChen'],
            status: 'Todo',
          ),
          _issue(
            43,
            'Example issue for BobHuang',
            assignees: ['BobHuang', 'AliceChen'],
            status: 'In review',
          ),
          _issue(44, 'Unassigned open issue'),
        ]),
      );
      final store = _MemoryStore();
      await tester.pumpWidget(
        PolarisApp(monitor: monitor, github: github, store: store),
      );
      await tester.pumpAndSettle();

      expect(find.text('All: 3'), findsNothing);
      expect(find.text('ExampleApp'), findsOneWidget);
      expect(find.text(defaultRepository), findsNothing);
      expect(find.text('Review: 1'), findsOneWidget);
      expect(find.text('In review'), findsNothing);
      expect(find.text('GitHub Issue Monitor'), findsNothing);
      for (final label in ['1 repo · 3 open issues', 'Every 10 min']) {
        final footerText = find.textContaining(label);
        final text = tester.widget<Text>(footerText);
        expect(text.maxLines, 1);
        expect(text.overflow, TextOverflow.ellipsis);
      }
      expect(find.text('AliceChen'), findsOneWidget);
      expect(find.text('BobHuang'), findsOneWidget);

      // The status filter lives in Setting → Status.
      Finder item(String status) => find.descendant(
        of: find.byKey(ValueKey('setting-status-$status')),
        matching: find.byWidgetPredicate(
          (widget) => widget is Switch || widget is CupertinoSwitch,
        ),
      );
      Future<void> openSettings() async {
        await tester.tap(find.byTooltip('Settings'));
        await tester.pumpAndSettle();
      }

      Future<void> closeSettings() async {
        await tester.pageBack();
        await tester.pumpAndSettle();
      }

      Future<void> toggle(List<String> statuses) async {
        await openSettings();
        for (final status in statuses) {
          await tester.tap(item(status));
          await tester.pumpAndSettle();
        }
        await closeSettings();
      }

      Future<Map<String, bool>> checked() async {
        await openSettings();
        final values = {
          for (final status in ['Todo', 'In review', ''])
            status: switch (tester.widget(item(status))) {
              final Switch toggle => toggle.value,
              final CupertinoSwitch toggle => toggle.value,
              _ => throw StateError('no switch'),
            },
        };
        await closeSettings();
        return values;
      }

      final reviewLink = find.ancestor(
        of: find.text('Review: 1'),
        matching: find.byType(InkWell),
      );
      expect(
        find.descendant(
          of: reviewLink,
          matching: find.byIcon(Icons.north_east),
        ),
        findsNothing,
      );
      await toggle(['In review']);
      expect(await checked(), {'Todo': true, 'In review': false, '': true});
      expect(store.hiddenStatuses, {'In review'});
      expect(find.text('BobHuang'), findsNothing);
      expect(_newIssues(1), findsOneWidget);
      expect(
        find.byKey(const ValueKey(IssueWatch(defaultRepository, ''))),
        findsNothing,
      );

      for (final entry in {
        'Todo: 1': 'status:"Todo"',
        'Review: 1': 'status:"In review"',
        'No status: 1': 'no:status',
        'S3: 2': '-status:"In review" -label:S1 -label:S2',
      }.entries) {
        await tester.tap(find.text(entry.key));
        await tester.pumpAndSettle();
        expect(github.openedUrls.last.host, 'github.com');
        expect(github.openedUrls.last.path, '/example/ExampleApp/issues');
        expect(
          github.openedUrls.last.queryParameters['q'],
          'is:issue is:open ${entry.value}',
        );
      }
      expect(await checked(), {'Todo': true, 'In review': false, '': true});
      expect(_newIssues(1), findsOneWidget);

      await toggle(['']);
      expect(await checked(), {'Todo': true, 'In review': false, '': false});
      // Unassigned issues still count when their status is hidden.
      expect(_newIssues(1), findsOneWidget);

      const member = IssueWatch(defaultRepository, 'AliceChen');
      final bar = tester.getRect(find.byKey(const ValueKey(member)));
      await tester.tapAt(Offset(bar.center.dx, bar.top + bar.height / 4));
      await tester.pumpAndSettle();
      expect(github.openedUrls.last.path, '/example/ExampleApp/issues');
      expect(
        github.openedUrls.last.queryParameters['q'],
        'is:issue is:open assignee:AliceChen -status:"In review" has:status',
      );
      expect(github.openedUrls, hasLength(5));
      expect(find.text('Search on GitHub'), findsNothing);
      expect(find.text('AliceChen'), findsOneWidget);

      await toggle(['Todo']);
      expect(find.text('All statuses hidden'), findsOneWidget);

      await toggle(['Todo', 'In review', '']);
      expect(find.text('BobHuang'), findsOneWidget);
      expect(await checked(), {'Todo': true, 'In review': true, '': true});
    },
  );

  testWidgets(
    'card header opens GitHub and the footer lists every repo in-app',
    (tester) async {
      final github = _GitHubFixture();
      final monitor = IssueMonitor(
        watches: const [
          IssueWatch('example/first'),
          IssueWatch('example/second'),
        ],
        openIssues: (repository) async => IssueSnapshot([
          _issue(
            repository.endsWith('first') ? 1 : 2,
            'Issue in $repository',
            assignees: ['someone'],
            status: 'Todo',
          ),
        ]),
      );
      await tester.pumpWidget(
        PolarisApp(monitor: monitor, github: github, store: _MemoryStore()),
      );
      await tester.pumpAndSettle();

      // The count opens GitHub; the name opens the repo's in-app list.
      await tester.tap(
        find.descendant(
          of: find.byKey(const ValueKey('card-count')).first,
          matching: find.text('1'),
        ),
      );
      await tester.pumpAndSettle();
      expect(github.openedUrls.single.path, '/example/first/issues');
      expect(find.text('Open Issues'), findsNothing);

      await tester.tap(find.text('first'));
      await tester.pumpAndSettle();
      expect(find.text('Open Issues'), findsOneWidget);
      expect(find.text('Issue in example/first'), findsOneWidget);
      expect(find.text('Issue in example/second'), findsNothing);
      await tester.pageBack();
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip('View all open issues'));
      await tester.pumpAndSettle();
      expect(find.text('Open Issues'), findsOneWidget);
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('open-count')),
          matching: find.text('2'),
        ),
        findsOneWidget,
      );
      expect(find.text('2 repos'), findsOneWidget);
      expect(find.text('Issue in example/first'), findsOneWidget);
      expect(find.text('Issue in example/second'), findsOneWidget);

      await tester.tap(find.text('Search on GitHub'));
      await tester.pumpAndSettle();
      expect(github.openedUrls.last.path, '/issues');
      expect(
        github.openedUrls.last.queryParameters['q'],
        'is:issue is:open repo:example/first repo:example/second',
      );
    },
  );

  testWidgets('restores the saved status filter on launch', (tester) async {
    final monitor = IssueMonitor(
      watches: [const IssueWatch(defaultRepository)],
      openIssues: (_) async => IssueSnapshot([
        _issue(42, 'Todo', assignees: ['AliceChen'], status: 'Todo'),
        _issue(43, 'Review', assignees: ['BobHuang'], status: 'In review'),
      ]),
    );
    await tester.pumpWidget(
      PolarisApp(
        monitor: monitor,
        github: _GitHubFixture(),
        store: _MemoryStore(),
        hiddenStatuses: const {'In review'},
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('AliceChen'), findsOneWidget);
    expect(find.text('BobHuang'), findsNothing);
  });

  testWidgets('shows every status until one is turned off', (tester) async {
    final store = _MemoryStore();
    final monitor = IssueMonitor(
      watches: [const IssueWatch(defaultRepository)],
      openIssues: (_) async => IssueSnapshot([
        _issue(42, 'Todo', assignees: ['AliceChen'], status: 'Todo'),
        _issue(43, 'Review', assignees: ['BobHuang'], status: 'In review'),
        _issue(44, 'None', assignees: ['CarolLin']),
        _issue(45, 'Doing', assignees: ['DanWu'], status: 'In progress'),
      ]),
    );
    await tester.pumpWidget(
      PolarisApp(
        monitor: monitor,
        github: _GitHubFixture(),
        store: store,
        hiddenStatuses: null,
      ),
    );
    await tester.pumpAndSettle();
    // Never chosen: everyone's issues, whatever their status.
    for (final name in ['AliceChen', 'BobHuang', 'CarolLin', 'DanWu']) {
      expect(find.text(name), findsOneWidget, reason: name);
    }

    // Setting → Status: every switch on; turning In review off hides it.
    await tester.tap(find.byTooltip('Settings'));
    await tester.pumpAndSettle();
    expect(find.text('Status'), findsOneWidget);
    // Every project status is listed, even with no issues; no presets.
    for (final status in projectStatuses) {
      expect(find.byKey(ValueKey('setting-status-$status')), findsOneWidget);
    }
    expect(find.byKey(const ValueKey('setting-status-presets')), findsNothing);
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('setting-status-count-In review')),
        matching: find.text('1'),
      ),
      findsOneWidget,
    );
    await tester.tap(
      find.descendant(
        of: find.byKey(const ValueKey('setting-status-In review')),
        matching: find.byWidgetPredicate(
          (widget) => widget is Switch || widget is CupertinoSwitch,
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(store.hiddenStatuses, {'In review'});
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.text('BobHuang'), findsNothing);
    expect(find.text('AliceChen'), findsOneWidget);
    expect(find.text('CarolLin'), findsOneWidget);
  });

  testWidgets('top bar shows the account and its work across every repo', (
    tester,
  ) async {
    final monitor = IssueMonitor(
      watches: const [IssueWatch.tagged('example/first')],
      openIssues: (_) async => const IssueSnapshot([]),
    );
    const assigned = 'is:open is:issue archived:false assignee:example-user';
    const review = 'is:open is:pr archived:false review-requested:example-user';
    const prAssigned = 'is:open is:pr archived:false assignee:example-user';
    const created = 'is:open is:pr archived:false author:example-user';
    final github = _GitHubFixture()
      ..searches.addAll({
        assigned: {'i1', 'i2'},
        review: {'p1'},
        prAssigned: {'p1', 'p2'},
        created: {'p3'},
      });
    final store = _MemoryStore();
    await tester.pumpWidget(
      PolarisApp(
        monitor: monitor,
        github: github,
        store: store,
        // All three shown (My PRs is off by default).
        settings: const ViewSettings(menuBar: {...WorkKind.values}),
      ),
    );
    await tester.pumpAndSettle();
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('account-chip')),
        matching: find.text('example-user'),
      ),
      findsOneWidget,
    );
    Finder counter(WorkKind kind, String count) => find.descendant(
      of: find.byKey(ValueKey('work-${kind.name}')),
      matching: find.text(count),
    );
    Finder dot(WorkKind kind) => find.byKey(ValueKey('work-${kind.name}-dot'));
    expect(counter(WorkKind.assignedIssues, '2'), findsOneWidget);
    // Assigned or review-requested, each PR once.
    expect(counter(WorkKind.actionPrs, '2'), findsOneWidget);
    expect(counter(WorkKind.createdPrs, '1'), findsOneWidget);
    // What's open at first sight is not new.
    for (final kind in WorkKind.values) {
      expect(dot(kind), findsNothing);
    }
    // The toolbar keeps its height.
    expect(tester.getSize(find.byType(Material).at(1)).height, 40);

    // A new issue and a new PR: red dots; new created PRs never get one.
    // Items that went away don't either.
    github.searches
      ..[assigned] = {'i2', 'i3'}
      ..[review] = {'p4'}
      ..[created] = {'p3', 'p5'};
    await tester.tap(find.byIcon(Icons.refresh));
    await tester.pumpAndSettle();
    expect(counter(WorkKind.assignedIssues, '2'), findsOneWidget);
    expect(counter(WorkKind.actionPrs, '3'), findsOneWidget);
    expect(dot(WorkKind.assignedIssues), findsOneWidget);
    expect(dot(WorkKind.actionPrs), findsOneWidget);
    expect(dot(WorkKind.createdPrs), findsNothing);

    // Opening the issues clears their dot and remembers what was seen.
    await tester.tap(find.byKey(const ValueKey('work-assignedIssues')));
    await tester.pumpAndSettle();
    expect(github.openedUrls.last.path, '/issues');
    expect(github.openedUrls.last.queryParameters['q'], assigned);
    expect(dot(WorkKind.assignedIssues), findsNothing);
    expect(dot(WorkKind.actionPrs), findsOneWidget);
    expect(store.seenWork['example-user:assignedIssues'], {'i2', 'i3'});

    // Only one closed since: still no dot.
    github.searches[assigned] = {'i3'};
    await tester.tap(find.byIcon(Icons.refresh));
    await tester.pumpAndSettle();
    expect(dot(WorkKind.assignedIssues), findsNothing);

    await tester.tap(find.byKey(const ValueKey('work-actionPrs')));
    await tester.pumpAndSettle();
    expect(github.openedUrls.last.path, '/pulls');
    expect(dot(WorkKind.actionPrs), findsNothing);

    // The pill opens the profile.
    await tester.tap(find.text('example-user'));
    await tester.pumpAndSettle();
    expect(
      github.openedUrls.last.toString(),
      'https://github.com/example-user',
    );
  });

  testWidgets(
    'Dock badge counts new items of the kinds Setting -> Notifications '
    'picks',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(420, 1600));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      const channel = MethodChannel('polaris/window');
      int? badge;
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (
        call,
      ) async {
        if (call.method == 'setDockBadge') badge = call.arguments as int;
        return null;
      });
      addTearDown(
        () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          channel,
          null,
        ),
      );
      var repoIssues = [_issue(1, 'Nobody yet')];
      final monitor = IssueMonitor(
        watches: const [IssueWatch.tagged('example/first')],
        openIssues: (_) async => IssueSnapshot(repoIssues),
      );
      const assigned = 'is:open is:issue archived:false assignee:example-user';
      const review =
          'is:open is:pr archived:false review-requested:example-user';
      final github = _GitHubFixture()
        ..searches.addAll({
          assigned: {'i1'},
          review: {'p1'},
        });
      final store = _MemoryStore();
      await tester.pumpWidget(
        PolarisApp(monitor: monitor, github: github, store: store),
      );
      await tester.pumpAndSettle();
      // What's there at first counts as seen.
      expect(badge, 0);

      // Two new issues and a new PR: 3.
      github.searches
        ..[assigned] = {'i1', 'i2', 'i3'}
        ..[review] = {'p1', 'p2'};
      await tester.tap(find.byIcon(Icons.refresh));
      await tester.pumpAndSettle();
      expect(badge, 3);

      // Assigned Issues opened from the menu bar: only the PR is left.
      await tester.binding.defaultBinaryMessenger.handlePlatformMessage(
        channel.name,
        channel.codec.encodeMethodCall(
          const MethodCall('menuBarOpen', 'assignedIssues'),
        ),
        (_) {},
      );
      await tester.pumpAndSettle();
      expect(badge, 1);

      // A new unassigned issue in a watched repo: not counted by default.
      repoIssues = [_issue(1, 'Nobody yet'), _issue(2, 'Also nobody')];
      await tester.tap(find.byIcon(Icons.refresh));
      await tester.pumpAndSettle();
      expect(badge, 1);

      // Setting → Notifications: New Issues on (+1), Action Required off
      // (-1); one switch for its notification and its badge.
      await tester.tap(find.byIcon(Icons.settings));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('setting-badge')), findsNothing);
      Future<void> toggle(NotifyKind kind) async {
        final tile = find.byKey(ValueKey('setting-notify-${kind.name}'));
        await tester.scrollUntilVisible(
          tile,
          200,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.ensureVisible(tile);
        await tester.pumpAndSettle();
        await tester.tap(
          find.descendant(
            of: tile,
            matching: find.byWidgetPredicate(
              (widget) => widget is Switch || widget is CupertinoSwitch,
            ),
          ),
        );
        await tester.pumpAndSettle();
      }

      await toggle(NotifyKind.newIssues);
      expect(badge, 2);
      await toggle(NotifyKind.actionPrs);
      expect(store.viewSettings?.notify, {
        NotifyKind.assignedIssues,
        NotifyKind.mentions,
        NotifyKind.newIssues,
      });
      expect(badge, 1);

      // The main switch off: no badge; on again: back.
      final main = find.byKey(const ValueKey('setting-notifications'));
      Future<void> toggleMain() async {
        await tester.ensureVisible(main);
        await tester.pumpAndSettle();
        await tester.tap(
          find.descendant(
            of: main,
            matching: find.byWidgetPredicate(
              (widget) => widget is Switch || widget is CupertinoSwitch,
            ),
          ),
        );
        await tester.pumpAndSettle();
      }

      // Every row's text starts at the same place, whatever its icon.
      await tester.ensureVisible(main);
      await tester.pumpAndSettle();
      double textLeft(String key, String text) => tester
          .getTopLeft(
            find.descendant(
              of: find.byKey(ValueKey(key)),
              matching: find.text(text),
            ),
          )
          .dx;
      final left = textLeft('setting-notifications', 'Notify Me');
      expect(
        textLeft('setting-notify-assignedIssues', 'Assigned Issues'),
        left,
      );
      expect(textLeft('setting-notify-actionPrs', 'Action Required'), left);
      expect(textLeft('setting-notify-newIssues', 'New Issues'), left);

      await toggleMain();
      expect(store.viewSettings?.notificationsOn, isFalse);
      expect(badge, 0);
      await toggleMain();
      expect(badge, 1);

      // The card's red badge opened: those count as seen.
      await tester.pageBack();
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('new-issues')));
      await tester.pumpAndSettle();
      expect(badge, 0);
      expect(store.seenUnassigned['example/first'], {'1', '2'});
    },
  );

  testWidgets('menu bar mirrors the work counters; Setting picks which', (
    tester,
  ) async {
    const channel = MethodChannel('polaris/window');
    final sent = <List<Map<Object?, Object?>>>[];
    double? spacing;
    bool? star;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (
      call,
    ) async {
      if (call.method == 'setMenuBar') {
        final arguments = call.arguments as Map<Object?, Object?>;
        spacing = arguments['spacing'] as double;
        star = arguments['star'] as bool;
        sent.add([
          for (final entry in arguments['entries'] as List)
            entry as Map<Object?, Object?>,
        ]);
      }
      return null;
    });
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        channel,
        null,
      ),
    );
    final monitor = IssueMonitor(
      watches: const [IssueWatch.tagged('example/first')],
      openIssues: (_) async => const IssueSnapshot([]),
    );
    const assigned = 'is:open is:issue archived:false assignee:example-user';
    const review = 'is:open is:pr archived:false review-requested:example-user';
    final github = _GitHubFixture()
      ..searches.addAll({
        assigned: {'i1', 'i2'},
        review: {'p1'},
      });
    final store = _MemoryStore();
    await tester.pumpWidget(
      PolarisApp(monitor: monitor, github: github, store: store),
    );
    await tester.pumpAndSettle();

    // All three in the menu, the first two in the bar by default.
    Map<String, Object?> entry(String id) => {
      for (final MapEntry(:key, :value)
          in sent.last.firstWhere((entry) => entry['id'] == id).entries)
        '$key': value,
    };
    expect(
      [for (final entry in sent.last) entry['id']],
      ['assignedIssues', 'actionPrs', 'createdPrs'],
    );
    expect(entry('assignedIssues'), containsPair('count', 2));
    expect(entry('assignedIssues'), containsPair('inBar', true));
    expect(entry('actionPrs'), containsPair('count', 1));
    expect(entry('actionPrs'), containsPair('inBar', true));
    expect(entry('createdPrs'), containsPair('count', 0));
    expect(entry('createdPrs'), containsPair('inBar', false));
    expect(entry('createdPrs')['title'], 'My Pull Requests');
    expect(spacing, ViewSettings.defaultMenuBarSpacing);
    expect(star, isFalse);

    // A new issue: its red dot in the menu bar too.
    github.searches[assigned] = {'i1', 'i2', 'i3'};
    await tester.tap(find.byIcon(Icons.refresh));
    await tester.pumpAndSettle();
    expect(entry('assignedIssues'), containsPair('unseen', true));

    // Picked from the menu bar's menu: opens it on GitHub, dot gone.
    await tester.binding.defaultBinaryMessenger.handlePlatformMessage(
      channel.name,
      channel.codec.encodeMethodCall(
        const MethodCall('menuBarOpen', 'assignedIssues'),
      ),
      (_) {},
    );
    await tester.pumpAndSettle();
    expect(github.openedUrls.last.queryParameters['q'], assigned);
    expect(entry('assignedIssues'), containsPair('unseen', false));

    // Setting → Menu Bar: Created PRs on, then everything off (no item).
    await tester.tap(find.byIcon(Icons.settings));
    await tester.pumpAndSettle();
    Future<void> toggle(WorkKind kind) async {
      final tile = find.byKey(ValueKey('setting-menu-bar-${kind.name}'));
      await tester.scrollUntilVisible(
        tile,
        100,
        scrollable: find.byType(Scrollable).first,
      );
      // Already built but scrolled past: bring it back.
      await tester.ensureVisible(tile);
      await tester.pumpAndSettle();
      await tester.tap(
        find.descendant(
          of: tile,
          matching: find.byWidgetPredicate(
            (widget) => widget is Switch || widget is CupertinoSwitch,
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    // Spacing: the slider's far end, then a tap on the row resets it.
    final slider = find.byKey(const ValueKey('setting-menu-bar-spacing'));
    await tester.ensureVisible(slider);
    await tester.pumpAndSettle();
    await tester.tapAt(tester.getRect(slider).centerRight - const Offset(2, 0));
    await tester.pumpAndSettle();
    expect(spacing, ViewSettings.maxMenuBarSpacing);
    expect(store.viewSettings?.menuBarSpacing, ViewSettings.maxMenuBarSpacing);

    await toggle(WorkKind.createdPrs);
    expect(store.viewSettings?.menuBar, WorkKind.values.toSet());
    // Simple (the default): picked, but at 0 it stays out of the bar.
    expect(
      store.viewSettings?.menuBarMode ?? MenuBarMode.simple,
      MenuBarMode.simple,
    );
    expect(entry('createdPrs'), containsPair('inBar', false));

    // All at 0: just the star.
    github.searches
      ..[assigned] = {}
      ..[review] = {};
    await tester.pageBack();
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.refresh));
    await tester.pumpAndSettle();
    for (final kind in WorkKind.values) {
      expect(entry(kind.name), containsPair('inBar', false));
    }
    expect(star, isTrue);

    // Full: every picked counter, even at 0; no star.
    await tester.tap(find.byIcon(Icons.settings));
    await tester.pumpAndSettle();
    Future<void> mode(MenuBarMode mode) async {
      final segment = find.byKey(
        ValueKey('setting-menu-bar-mode-${mode.name}'),
      );
      await tester.scrollUntilVisible(
        segment,
        100,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.ensureVisible(segment);
      await tester.pumpAndSettle();
      await tester.tap(segment);
      await tester.pumpAndSettle();
    }

    await mode(MenuBarMode.full);
    expect(store.viewSettings?.menuBarMode, MenuBarMode.full);
    expect(entry('createdPrs'), containsPair('inBar', true));
    expect(star, isFalse);

    // Off: nothing in the bar, no star; the counters' switches disabled.
    await mode(MenuBarMode.off);
    expect(store.viewSettings?.menuBarMode, MenuBarMode.off);
    for (final kind in WorkKind.values) {
      expect(entry(kind.name), containsPair('inBar', false));
    }
    expect(star, isFalse);
    await toggle(WorkKind.createdPrs);
    expect(store.viewSettings?.menuBar, WorkKind.values.toSet());

    await mode(MenuBarMode.full);
    for (final kind in WorkKind.values) {
      await toggle(kind);
    }
    expect(sent.last, isEmpty);
    expect(star, isFalse);
    expect(store.viewSettings?.menuBar, isEmpty);
  });

  testWidgets('work counters reload on new notifications and on return', (
    tester,
  ) async {
    final monitor = IssueMonitor(
      watches: const [IssueWatch.tagged('example/first')],
      openIssues: (_) async => const IssueSnapshot([]),
    );
    const assigned = 'is:open is:issue archived:false assignee:example-user';
    final github = _GitHubFixture()..searches[assigned] = {'i1'};
    await tester.pumpWidget(
      PolarisApp(monitor: monitor, github: github, store: _MemoryStore()),
    );
    await tester.pumpAndSettle();
    Finder assignedCount(String count) => find.descendant(
      of: find.byKey(const ValueKey('work-assignedIssues')),
      matching: find.text(count),
    );
    expect(assignedCount('1'), findsOneWidget);
    // The first check only sets the baseline.
    expect(github.notificationChecks, 1);

    // Assigned on GitHub: no notification yet, nothing reloads.
    github.searches[assigned] = {'i1', 'i2'};
    await tester.pump(const Duration(minutes: 1));
    await tester.pumpAndSettle();
    expect(github.notificationChecks, 2);
    expect(assignedCount('1'), findsOneWidget);

    // Its notification arrives: the next minute's check reloads the counts,
    // long before the 10-minute refresh.
    github.notifications++;
    await tester.pump(const Duration(minutes: 1));
    await tester.pumpAndSettle();
    expect(assignedCount('2'), findsOneWidget);

    // Opened on GitHub, closed there by the user (no notification for
    // their own change): coming back to Polaris reloads.
    await tester.tap(find.byKey(const ValueKey('work-assignedIssues')));
    await tester.pumpAndSettle();
    github.searches[assigned] = {'i2'};
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await tester.pump();
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(assignedCount('1'), findsOneWidget);
  });

  testWidgets('menu bar menu: a Mentions section while there are unread '
      'ones; picking one opens and reads it', (tester) async {
    const channel = MethodChannel('polaris/window');
    Map<Object?, Object?>? sent;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (
      call,
    ) async {
      if (call.method == 'setMenuBar') {
        sent = call.arguments as Map<Object?, Object?>;
      }
      return null;
    });
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        channel,
        null,
      ),
    );
    final github = _GitHubFixture()
      ..unread.addAll([
        for (var i = 1; i <= 12; i++)
          (
            id: '$i',
            reason: 'mention',
            title: 'Thread $i',
            repository: 'example/first',
            type: 'Issue',
            url: Uri.parse('https://github.com/example/first/issues/$i'),
            latestComment: i == 12 ? 'https://api.github.com/c/12' : null,
            updatedAt: DateTime.utc(2026, 1, 1, 0, i),
          ),
      ])
      ..comments['https://api.github.com/c/12'] = (
        author: 'someone',
        body: '@example-user hi',
        url: Uri.parse(
          'https://github.com/example/first/issues/12#issuecomment-1',
        ),
      );
    final monitor = IssueMonitor(
      watches: const [IssueWatch.tagged('example/first')],
      openIssues: (_) async => const IssueSnapshot([]),
    );
    await tester.pumpWidget(
      PolarisApp(
        monitor: monitor,
        github: github,
        store: _MemoryStore(),
        // Setting → Menu Bar → Mentions on (off by default), Compact.
        settings: const ViewSettings(menuBarMentions: true),
      ),
    );
    await tester.pumpAndSettle();

    List<Map<Object?, Object?>> mentions() => [
      for (final mention in sent!['mentions'] as List)
        mention as Map<Object?, Object?>,
    ];
    // Newest first, ten of the twelve; @ 12 in the bar too.
    expect(sent!['mentionCount'], 12);
    expect(sent!['mentionsInBar'], isTrue);
    expect(mentions(), hasLength(10));
    expect(mentions().first, {
      'id': '12',
      'title': 'Thread 12',
      'detail': 'first #12 · @someone',
    });

    Future<void> pick(String id) async {
      await tester.binding.defaultBinaryMessenger.handlePlatformMessage(
        channel.name,
        channel.codec.encodeMethodCall(MethodCall('menuBarOpen', id)),
        (_) {},
      );
      await tester.pumpAndSettle();
    }

    await pick('mention:12');
    expect(
      github.openedUrls.last,
      Uri.parse('https://github.com/example/first/issues/12#issuecomment-1'),
    );
    expect(github.readThreads, ['12']);
    expect(sent!['mentionCount'], 11);

    await pick('mentions:all');
    expect(github.openedUrls.last.path, '/notifications');

    // Mark All as Read: the section goes away; Compact: so does the @.
    await pick('mentions:read');
    expect(github.readThreads, hasLength(12));
    expect(sent!['mentionCount'], 0);
    expect(mentions(), isEmpty);
    expect(sent!['mentionsInBar'], isFalse);
  });

  testWidgets('@ counter: only while mentions are unread; opening one reads '
      'it; new ones notify', (tester) async {
    const channel = MethodChannel('polaris/window');
    final posted = <Map<Object?, Object?>>[];
    var badge = 0;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (
      call,
    ) async {
      if (call.method == 'notify') {
        posted.add(call.arguments as Map<Object?, Object?>);
      }
      if (call.method == 'setDockBadge') badge = call.arguments as int;
      return null;
    });
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        channel,
        null,
      ),
    );
    GitHubNotification thread(String id, String reason, int minute) => (
      id: id,
      reason: reason,
      title: 'Thread $id',
      repository: 'example/first',
      type: 'Issue',
      url: Uri.parse('https://github.com/example/first/issues/$id'),
      latestComment: 'https://api.github.com/comments/$id',
      updatedAt: DateTime.utc(2026, 1, 1, 0, minute),
    );
    GitHubComment comment(String id, String body) => (
      author: 'someone',
      body: body,
      url: Uri.parse(
        'https://github.com/example/first/issues/$id#issuecomment-$id',
      ),
    );
    final github = _GitHubFixture()
      ..unread.addAll([
        thread('1', 'mention', 1),
        thread('2', 'assign', 2),
        thread('3', 'team_mention', 3),
      ])
      ..comments['https://api.github.com/comments/1'] = comment(
        '1',
        '@example-user take a look',
      );
    final monitor = IssueMonitor(
      watches: const [IssueWatch.tagged('example/first')],
      openIssues: (_) async => const IssueSnapshot([]),
    );
    await tester.pumpWidget(
      PolarisApp(monitor: monitor, github: github, store: _MemoryStore()),
    );
    await tester.pumpAndSettle();

    // Unread at launch: listed (team ones off by default), not notified.
    final counter = find.byKey(const ValueKey('work-mentions'));
    expect(
      find.descendant(of: counter, matching: find.text('1')),
      findsOneWidget,
    );
    expect(badge, 1);
    expect(posted, isEmpty);

    await tester.tap(counter);
    await tester.pumpAndSettle();
    expect(find.text('Thread 1'), findsOneWidget);
    expect(find.text('Thread 3'), findsNothing);
    expect(find.textContaining('@someone'), findsOneWidget);

    // Opened: at its comment, read on GitHub; the @ stays at 0, no dot.
    await tester.tap(find.byKey(const ValueKey('mention-1')));
    await tester.pumpAndSettle();
    expect(
      github.openedUrls.last,
      Uri.parse('https://github.com/example/first/issues/1#issuecomment-1'),
    );
    expect(github.readThreads, ['1']);
    expect(
      find.descendant(of: counter, matching: find.text('0')),
      findsOneWidget,
    );
    expect(find.byKey(const ValueKey('work-mentions-dot')), findsNothing);
    expect(badge, 0);
    await tester.tap(counter);
    await tester.pumpAndSettle();
    expect(find.text('No unread mentions'), findsOneWidget);
    expect(find.byKey(const ValueKey('mentions-mark-all-read')), findsNothing);
    await tester.tapAt(const Offset(5, 400));
    await tester.pumpAndSettle();

    // A new mention arrives: a notification. A later comment in a
    // mentioned thread that doesn't @ me lists quietly.
    github
      ..unread.addAll([thread('4', 'mention', 4), thread('5', 'mention', 5)])
      ..comments['https://api.github.com/comments/4'] = comment(
        '4',
        'cc @Example-User',
      )
      ..comments['https://api.github.com/comments/5'] = comment('5', 'thanks!');
    github.notifications++;
    await tester.pump(const Duration(minutes: 1));
    await tester.pumpAndSettle();
    expect(
      find.descendant(of: counter, matching: find.text('2')),
      findsOneWidget,
    );
    expect(posted, hasLength(1));
    expect(posted.single['title'], '@someone mentioned you');
    expect(posted.single['kind'], 'mentions');
  });

  testWidgets('@ list fits a small window: titles wrap to two lines, many '
      'mentions scroll above the actions', (tester) async {
    // The window itself (MediaQuery too), not only the surface.
    tester.view
      ..devicePixelRatio = 1
      ..physicalSize = const Size(380, 420);
    addTearDown(tester.view.reset);
    final github = _GitHubFixture()
      ..unread.addAll([
        for (var i = 1; i <= 30; i++)
          (
            id: '$i',
            reason: 'mention',
            title:
                'fix(flux): report jobs that fail before they start so '
                'nobody waits on them forever, number $i',
            repository: 'example/a-rather-long-repository-name',
            type: 'Issue',
            url: Uri.parse('https://github.com/example/first/issues/$i'),
            latestComment: null,
            updatedAt: DateTime.utc(2026, 1, 1, 0, i),
          ),
      ]);
    final monitor = IssueMonitor(
      watches: const [IssueWatch.tagged('example/first')],
      openIssues: (_) async => const IssueSnapshot([]),
    );
    await tester.pumpWidget(
      PolarisApp(monitor: monitor, github: github, store: _MemoryStore()),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('work-mentions')));
    await tester.pumpAndSettle();

    // Inside the window, both ways.
    final list = tester.getRect(find.byKey(const ValueKey('mentions-list')));
    expect(list.left, greaterThanOrEqualTo(0));
    expect(list.right, lessThanOrEqualTo(380));
    expect(list.bottom, lessThan(420));
    final title = tester.widget<Text>(find.textContaining('number 30').first);
    expect(title.maxLines, 2);
    // The actions show without scrolling; the newest mention is first.
    final markAll = find.byKey(const ValueKey('mentions-mark-all-read'));
    expect(tester.getRect(markAll).bottom, lessThanOrEqualTo(420));
    expect(tester.getRect(markAll).top, greaterThan(list.bottom));
    expect(
      tester.getRect(find.byKey(const ValueKey('mention-30'))).top,
      lessThan(tester.getRect(find.byKey(const ValueKey('mention-29'))).top),
    );
    // The oldest is further down the list, reached by scrolling.
    await tester.scrollUntilVisible(
      find.byKey(const ValueKey('mention-1')),
      200,
      scrollable: find.descendant(
        of: find.byKey(const ValueKey('mentions-list')),
        matching: find.byType(Scrollable),
      ),
    );
    expect(find.byKey(const ValueKey('mention-1')).hitTestable(), findsOne);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Setting → Menu Bar picks the toolbar counters too', (
    tester,
  ) async {
    final settings = ValueNotifier(const ViewSettings());
    await tester.pumpWidget(
      PolarisApp(
        monitor: IssueMonitor(
          watches: const [IssueWatch.tagged('example/first')],
          openIssues: (_) async => const IssueSnapshot([]),
        ),
        github: _GitHubFixture(),
        store: _MemoryStore(),
        settings: settings.value,
      ),
    );
    await tester.pumpAndSettle();
    Finder shown(String id) => find.byKey(ValueKey('work-$id'));
    // By default: Assigned Issues, Action Required and @; not My PRs.
    expect(shown('assignedIssues'), findsOneWidget);
    expect(shown('actionPrs'), findsOneWidget);
    expect(shown('createdPrs'), findsNothing);
    expect(shown('mentions'), findsOneWidget);

    await tester.tap(find.byIcon(Icons.settings));
    await tester.pumpAndSettle();
    Future<void> toggle(String key) async {
      final tile = find.byKey(ValueKey(key));
      await tester.scrollUntilVisible(
        tile,
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      await tester.tap(
        find.descendant(
          of: tile,
          matching: find.byWidgetPredicate(
            (widget) => widget is Switch || widget is CupertinoSwitch,
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    await toggle('setting-menu-bar-createdPrs');
    await toggle('setting-menu-bar-mentions');
    await toggle('setting-menu-bar-assignedIssues');
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(shown('assignedIssues'), findsNothing);
    expect(shown('actionPrs'), findsOneWidget);
    expect(shown('createdPrs'), findsOneWidget);
    expect(shown('mentions'), findsNothing);
  });

  testWidgets('the login shows in full or not at all', (tester) async {
    final monitor = IssueMonitor(
      watches: const [IssueWatch.tagged('example/first')],
      openIssues: (_) async => const IssueSnapshot([]),
    );
    final github = _GitHubFixture();
    Future<void> show(double width) async {
      await tester.binding.setSurfaceSize(Size(width, 800));
      await tester.pumpWidget(
        PolarisApp(monitor: monitor, github: github, store: _MemoryStore()),
      );
      await tester.pumpAndSettle();
    }

    addTearDown(() => tester.binding.setSurfaceSize(null));
    await show(600);
    expect(find.text('example-user'), findsOneWidget);
    expect(find.byKey(const ValueKey('account-name-hidden')), findsNothing);

    // Too narrow for the whole login: no "exam…", just the avatar and
    // counters.
    await show(250);
    expect(find.text('example-user'), findsNothing);
    expect(find.byKey(const ValueKey('account-name-hidden')), findsOneWidget);
    expect(find.byKey(const ValueKey('work-assignedIssues')), findsOneWidget);
  });

  testWidgets(
    'stacks issue statuses proportionally and highlights only the bar on hover',
    (tester) async {
      const member = IssueWatch(defaultRepository, 'AliceChen');
      final monitor = IssueMonitor(
        watches: [const IssueWatch(defaultRepository)],
        openIssues: (_) async => IssueSnapshot([
          _issue(
            41,
            'First todo',
            status: 'Todo',
            labels: ['S1'],
            assignees: [member.assignee!],
          ),
          _issue(
            42,
            'Second todo',
            status: 'Todo',
            labels: ['bug', 's1'],
            assignees: [member.assignee!],
          ),
          _issue(
            43,
            'In review',
            status: 'In review',
            assignees: [member.assignee!],
          ),
        ]),
      );
      await tester.pumpWidget(
        PolarisApp(
          monitor: monitor,
          github: _GitHubFixture(),
          store: _MemoryStore(),
        ),
      );
      await tester.pumpAndSettle();

      final bar = find.byKey(const ValueKey(member));
      Finder segment(String status, {bool hovered = false}) {
        final context = tester.element(bar);
        final baseColor = status.severityColor(context);
        final dark = Theme.of(context).brightness == Brightness.dark;
        final color = hovered
            ? Color.lerp(baseColor, dark ? Colors.white : Colors.black, 0.18)
            : baseColor;
        return find.descendant(
          of: bar,
          matching: find.byWidgetPredicate(
            (widget) => widget is ColoredBox && widget.color == color,
          ),
        );
      }

      // S1 (red) stacks at the bottom, unlabeled issues count as S3 (green).
      final todo = tester.getRect(segment('S1'));
      final review = tester.getRect(segment('S3'));
      expect(todo.height, closeTo(review.height * 2, 0.01));
      expect(todo.top, closeTo(review.bottom, 0.01));

      final barTap = find.descendant(of: bar, matching: find.byType(InkWell));
      expect(tester.widget<InkWell>(barTap).hoverColor, Colors.transparent);
      // Press feedback stays on the bar (no ripple across the column).
      expect(
        tester.widget<InkWell>(barTap).splashFactory,
        NoSplash.splashFactory,
      );
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer(location: Offset.zero);
      await mouse.moveTo(todo.center);
      await tester.pump();
      expect(segment('S1', hovered: true), findsOneWidget);
      expect(segment('S3', hovered: true), findsOneWidget);
      expect(find.textContaining('AliceChen · 3 '), findsNothing);
      expect(
        find.descendant(of: bar, matching: find.text('AliceChen')),
        findsOneWidget,
      );
      // Hovering a bar shows no popup.
      expect(find.text('S1: 2 · S3: 1\nTodo: 2 · Review: 1'), findsNothing);

      await mouse.removePointer();
      await tester.pumpAndSettle();
      expect(segment('Todo'), findsOneWidget);

      expect(
        find.descendant(of: bar, matching: find.text('All statuses')),
        findsNothing,
      );
      expect(
        find.descendant(of: bar, matching: find.text('3')),
        findsOneWidget,
      );
    },
  );

  // Plain names, and names with initials before the surname.
  for (final (login, given) in [
    ('CarolynLin', 'Carolyn'),
    ('WinnieYCWu', 'Winnie'),
  ]) {
    testWidgets('drops the surname before shrinking a narrow label: $login', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(1300, 374));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final member = IssueWatch(defaultRepository, login);
      const otherMembers = [
        'One',
        'Two',
        'Three',
        'Four',
        'Five',
        'Six',
        'Seven',
      ];
      final monitor = IssueMonitor(
        watches: [const IssueWatch(defaultRepository)],
        openIssues: (_) async => IssueSnapshot([
          for (var index = 0; index < 5; index++)
            _issue(
              index,
              'Issue $index',
              status: 'Todo',
              assignees: [member.assignee!],
            ),
          for (final (index, login) in otherMembers.indexed)
            _issue(
              index + 5,
              'Issue for $login',
              status: 'Todo',
              assignees: [login],
            ),
        ]),
      );

      await tester.pumpWidget(
        PolarisApp(
          monitor: monitor,
          github: _GitHubFixture(),
          store: _MemoryStore(),
          // Only the labels' totals as text, not the bars' counts.
          settings: const ViewSettings(showCounts: false),
        ),
      );
      await tester.pumpAndSettle();

      final bar = find.byKey(ValueKey(member));
      final fullName = find.descendant(of: bar, matching: find.text(login));
      final total = find.descendant(of: bar, matching: find.text('5'));
      final width =
          tester.getSize(fullName).width + tester.getSize(total).width;
      final window = tester.getSize(find.byType(Scaffold));
      await tester.binding.setSurfaceSize(
        Size(
          window.width - tester.getSize(bar).width * 8 + (width + 1) * 8,
          window.height,
        ),
      );
      await tester.pumpAndSettle();

      expect(fullName, findsNothing);
      final givenName = find.descendant(of: bar, matching: find.text(given));
      expect(givenName, findsOneWidget);
      expect(total, findsOneWidget);
    });
  }

  testWidgets('can save a repo alone and open its entire issue list', (
    tester,
  ) async {
    final store = _MemoryStore();
    final monitor = IssueMonitor(
      openIssues: (_) async => IssueSnapshot([
        _issue(44, 'Unassigned open issue'),
        _issue(
          45,
          'Assigned open issue',
          assignees: ['first-user'],
          status: 'Todo',
        ),
      ]),
      watches: [],
    );
    await tester.pumpWidget(
      PolarisApp(monitor: monitor, github: _GitHubFixture(), store: store),
    );
    await tester.pumpAndSettle();

    Future<void> tap(Finder finder) async {
      await tester.tap(finder);
      await tester.pumpAndSettle();
    }

    // The bottom bar's + opens Add Watch directly.
    // The bottom bar's Watches button opens the watch list.
    await tap(find.byTooltip('Watches'));
    await tap(find.text('Add Watch'));
    await tap(find.text('Repo'));
    await tap(find.text('example/first'));
    await tap(find.text('Save'));

    expect(store.watches, [const IssueWatch.tagged('example/first')]);
    expect(find.text('first'), findsOneWidget);
    expect(find.text('All labels'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();

    expect(_newIssues(1), findsOneWidget);
    await tap(find.byTooltip('View all open issues'));
    expect(find.text('Open Issues'), findsOneWidget);
    expect(find.text('Unassigned open issue'), findsOneWidget);
    expect(find.text('Assigned open issue'), findsOneWidget);
  });

  testWidgets('adds, edits and deletes a monitor using GitHub options', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(690, 374));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final store = _MemoryStore();
    final monitor = IssueMonitor(
      openIssues: (_) async => const IssueSnapshot([]),
      watches: [],
    );
    await tester.pumpWidget(
      PolarisApp(monitor: monitor, github: _GitHubFixture(), store: store),
    );
    await tester.pumpAndSettle();

    Future<void> tap(Finder finder) async {
      await tester.tap(finder);
      await tester.pumpAndSettle();
    }

    // The bottom bar's Watches page lists, edits and deletes watches.
    await tap(find.byTooltip('Watches'));
    expect(find.text('example-user'), findsOneWidget);
    await tap(find.text('Add Watch'));
    expect(find.text('Assignee (optional)'), findsNothing);
    expect(find.text('Status (optional)'), findsNothing);
    await tap(find.text('Repo'));
    await tap(find.text('example/first'));
    expect(find.text('All labels'), findsOneWidget);
    await tap(find.text('Labels'));
    await tap(find.byKey(const ValueKey('label-all')));
    await tap(find.byKey(const ValueKey('label-toggle-bug')));
    await tap(find.byKey(const ValueKey('label-apply')));
    await tester.pumpAndSettle();
    expect(find.text('bug'), findsOneWidget);
    await tap(find.text('Save'));

    expect(store.watches, [
      const IssueWatch.tagged('example/first', {'bug'}),
    ]);
    expect(find.text('bug'), findsOneWidget);

    await tap(find.byTooltip('Edit watch'));
    await tap(find.text('Repo'));
    await tap(find.text('example/second'));
    final saveButton = tester.widget<FilledButton>(
      find.widgetWithText(FilledButton, 'Save'),
    );
    expect(saveButton.onPressed, isNotNull);
    // A new repo starts over with All tags.
    expect(find.text('All labels'), findsOneWidget);
    await tap(find.text('Save'));

    expect(store.watches, [const IssueWatch.tagged('example/second')]);
    expect(find.text('All labels'), findsOneWidget);

    await tap(find.byTooltip('Delete watch'));
    expect(store.watches, isEmpty);
    expect(monitor.watches, isEmpty);
    expect(find.text('No watches yet.'), findsOneWidget);
  });

  testWidgets('the same repo and tags can be watched more than once', (
    tester,
  ) async {
    final store = _MemoryStore();
    final monitor = IssueMonitor(
      openIssues: (_) async => const IssueSnapshot([]),
      watches: [const IssueWatch.tagged('example/first')],
    );
    await tester.pumpWidget(
      PolarisApp(monitor: monitor, github: _GitHubFixture(), store: store),
    );
    await tester.pumpAndSettle();

    Future<void> tap(Finder finder) async {
      await tester.tap(finder);
      await tester.pumpAndSettle();
    }

    await tap(find.byTooltip('Watches'));
    await tap(find.text('Add Watch'));
    await tap(find.text('Repo'));
    await tap(find.text('example/first'));
    await tap(find.text('Save'));

    expect(store.watches, [
      const IssueWatch.tagged('example/first'),
      const IssueWatch.tagged('example/first'),
    ]);
    await tester.pageBack();
    await tester.pumpAndSettle();
    // One card per watch on the dashboard, each with its own key.
    expect(find.byKey(const ValueKey('example/first~0')), findsOneWidget);
    expect(find.byKey(const ValueKey('example/first~1')), findsOneWidget);
  });

  testWidgets('tag list: + Card adds a repo-tag card; ✓ Card removes it', (
    tester,
  ) async {
    // As narrow as the real window: + Card buttons must still fit.
    await tester.binding.setSurfaceSize(const Size(320, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final store = _MemoryStore();
    final monitor = IssueMonitor(
      openIssues: (_) async => IssueSnapshot([
        _issue(1, 'Bug', labels: ['bug']),
        _issue(2, 'Agent', labels: ['ai-agent']),
        _issue(3, 'Both', labels: ['bug', 'ai-agent']),
        _issue(4, 'Phone', labels: ['iOS']),
      ]),
      watches: [
        const IssueWatch.tagged('example/first'),
        const IssueWatch.tagged('example/first', {'iOS'}),
      ],
    );
    final github = _GitHubFixture();
    await tester.pumpWidget(
      PolarisApp(monitor: monitor, github: github, store: store),
    );
    await tester.pumpAndSettle();

    await tester.tap(
      find.descendant(
        of: find.byKey(const ValueKey('example/first~0')),
        matching: find.byKey(const ValueKey('tag-filter')),
      ),
    );
    await tester.pumpAndSettle();
    expect(
      tester.widget<Text>(find.byKey(const ValueKey('label-repo'))).data,
      'first',
    );

    // ↗ opens just that tag's open issues on GitHub; + Card still fits.
    await tester.tap(find.byKey(const ValueKey('open-tag-ai-agent')));
    await tester.pumpAndSettle();
    expect(github.openedUrls.last.path, '/example/first/issues');
    expect(
      github.openedUrls.last.queryParameters['q'],
      'is:issue is:open label:"ai-agent"',
    );
    expect(
      tester.getRect(find.byKey(const ValueKey('add-card-ai-agent'))).right,
      lessThanOrEqualTo(320),
    );

    // Toggles are a draft until ✓.
    await tester.tap(find.byKey(const ValueKey('label-all')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('label-toggle-bug')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('label-toggle-ai-agent')));
    await tester.pump();
    expect(monitor.watches, [
      const IssueWatch.tagged('example/first'),
      const IssueWatch.tagged('example/first', {'iOS'}),
    ]);
    expect(tester.takeException(), isNull);

    // A tag that already has its own card shows ✓ Card (filled).
    bool carded(String tag) => tester
        .widgetList(
          find.descendant(
            of: find.byKey(ValueKey('add-card-$tag')),
            matching: find.byIcon(Icons.check),
          ),
        )
        .isNotEmpty;
    expect(carded('iOS'), isTrue);
    expect(carded('ai-agent'), isFalse);

    // No right-click menu any more.
    await tester.tap(
      find.byKey(const ValueKey('label-toggle-ai-agent')),
      buttons: kSecondaryButton,
    );
    await tester.pumpAndSettle();
    expect(find.text('New card: first · ai-agent'), findsNothing);

    // + Card adds a card right away; ✓ Card removes it again.
    Future<void> press(String tag) async {
      await tester.tap(find.byKey(ValueKey('add-card-$tag')));
      // Mid-toast: it fades out by itself after two seconds.
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
    }

    await press('ai-agent');
    expect(find.text('Added card: first · ai-agent'), findsOneWidget);
    expect(carded('ai-agent'), isTrue);
    await tester.pumpAndSettle();
    expect(monitor.watches, [
      const IssueWatch.tagged('example/first'),
      const IssueWatch.tagged('example/first', {'ai-agent'}),
      const IssueWatch.tagged('example/first', {'iOS'}),
    ]);
    await press('ai-agent');
    expect(find.text('Removed card: first · ai-agent'), findsOneWidget);
    expect(carded('ai-agent'), isFalse);
    await tester.pumpAndSettle();
    expect(monitor.watches, [
      const IssueWatch.tagged('example/first'),
      const IssueWatch.tagged('example/first', {'iOS'}),
    ]);
    await press('ai-agent');
    await tester.pumpAndSettle();

    // ✓ applies the draft to the card the page was opened from.
    await tester.tap(find.byKey(const ValueKey('label-apply')));
    await tester.pumpAndSettle();
    expect(monitor.watches, [
      const IssueWatch.tagged('example/first', {'bug', 'ai-agent'}),
      const IssueWatch.tagged('example/first', {'ai-agent'}),
      const IssueWatch.tagged('example/first', {'iOS'}),
    ]);
    expect(store.watches, monitor.watches);

    // From the last card's list: removing the ai-agent card above it
    // shifts it up, and its ✓ still changes that card, not a neighbor.
    await tester.tap(find.byKey(const ValueKey('tag-filter')).last);
    await tester.pumpAndSettle();
    expect(carded('ai-agent'), isTrue);
    // Its own tag isn't "another card": nothing to remove there.
    expect(carded('iOS'), isFalse);
    await press('ai-agent');
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('label-toggle-bug')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('label-apply')));
    await tester.pumpAndSettle();
    expect(monitor.watches, [
      const IssueWatch.tagged('example/first', {'bug', 'ai-agent'}),
      const IssueWatch.tagged('example/first', {'iOS', 'bug'}),
    ]);
  });

  testWidgets('card right-click menu clones and removes', (tester) async {
    await tester.binding.setSurfaceSize(const Size(420, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final store = _MemoryStore();
    final monitor = IssueMonitor(
      openIssues: (_) async => IssueSnapshot([
        _issue(1, 'Bug', labels: ['bug']),
        _issue(2, 'Phone', labels: ['iOS']),
      ]),
      watches: [
        const IssueWatch.tagged('example/first', {'iOS'}),
      ],
    );
    final contextMenu = _FakeContextMenu();
    await tester.pumpWidget(
      PolarisApp(
        monitor: monitor,
        github: _GitHubFixture(),
        store: store,
        contextMenu: contextMenu,
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('label-filter')), findsNothing);

    Future<void> menu(String item) async {
      await tester.tap(
        find.byKey(const ValueKey('example/first#iOS~0')),
        buttons: kSecondaryButton,
      );
      await tester.pumpAndSettle();
      contextMenu.select(item);
      await tester.pumpAndSettle();
    }

    // Clone, Copy as Image, separator, Layout, Always on Top, separator,
    // Remove.
    await tester.tap(
      find.byKey(const ValueKey('example/first#iOS~0')),
      buttons: kSecondaryButton,
    );
    expect(contextMenu.labels, [
      'Clone',
      'Copy as Image',
      null,
      'Layout',
      'Always on Top',
      null,
      'Remove',
    ]);

    // Copy as Image: the card as a PNG, handed to the native clipboard.
    Uint8List? copied;
    const window = MethodChannel('polaris/window');
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(window, (call) async {
      if (call.method == 'copyImage') copied = call.arguments as Uint8List;
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(window, null));
    await tester.pumpAndSettle();
    // Rendering to an image needs real async work.
    await tester.runAsync(() async {
      contextMenu.select('Copy as Image');
      for (var i = 0; i < 50 && copied == null; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
    });
    await tester.pump();
    expect(copied, isNotNull);
    expect(copied!.sublist(0, 4), [0x89, 0x50, 0x4E, 0x47]); // PNG
    expect(find.text('Card copied to the clipboard'), findsOneWidget);
    await tester.pumpAndSettle(const Duration(seconds: 5));
    await menu('Clone');
    expect(monitor.watches, [
      const IssueWatch.tagged('example/first', {'iOS'}),
      const IssueWatch.tagged('example/first', {'iOS'}),
    ]);
    expect(store.watches, monitor.watches);
    expect(find.byKey(const ValueKey('example/first#iOS~1')), findsOneWidget);

    await menu('Remove');
    expect(monitor.watches, [
      const IssueWatch.tagged('example/first', {'iOS'}),
    ]);
    expect(store.watches, monitor.watches);
  });

  testWidgets('Remove shows a toast that fades out by itself', (tester) async {
    final monitor = IssueMonitor(
      openIssues: (_) async => const IssueSnapshot([]),
      watches: [const IssueWatch.tagged('example/first')],
    );
    final contextMenu = _FakeContextMenu();
    await tester.pumpWidget(
      PolarisApp(
        monitor: monitor,
        github: _GitHubFixture(),
        store: _MemoryStore(),
        contextMenu: contextMenu,
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(
      find.byKey(const ValueKey('example/first~0')),
      buttons: kSecondaryButton,
    );
    await tester.pumpAndSettle();
    contextMenu.select('Remove');
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));

    expect(find.text('Removed first · All labels'), findsOneWidget);
    expect(find.byType(SnackBar), findsNothing);
    expect(find.text('Undo'), findsNothing);

    await tester.pump(const Duration(seconds: 2));
    expect(find.text('Removed first · All labels'), findsNothing);
  });

  testWidgets("a tagged card's member bar opens GitHub with its tags", (
    tester,
  ) async {
    final github = _GitHubFixture();
    final monitor = IssueMonitor(
      openIssues: (_) async => IssueSnapshot([
        _issue(
          1,
          'Credit',
          assignees: ['AliceChen'],
          labels: ['ai-agent-credit'],
        ),
        _issue(2, 'Other', assignees: ['AliceChen'], labels: ['bug']),
      ]),
      watches: [
        const IssueWatch.tagged('example/first', {'ai-agent-credit'}),
      ],
    );
    await tester.pumpWidget(
      PolarisApp(monitor: monitor, github: github, store: _MemoryStore()),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.textContaining('AliceChen'));
    await tester.pumpAndSettle();
    expect(
      github.openedUrls.single.queryParameters['q'],
      'is:issue is:open assignee:AliceChen label:"ai-agent-credit"',
    );
  });

  testWidgets('tapping anywhere on the tag row opens the tag list', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(420, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final store = _MemoryStore();
    const all = IssueWatch.tagged('example/first');
    const saved = IssueWatch.tagged('example/first', {'bug', 'iOS'});
    final monitor = IssueMonitor(
      openIssues: (_) async => IssueSnapshot([
        _issue(1, 'Bug', labels: ['bug']),
        _issue(2, 'Phone', labels: ['iOS']),
        _issue(3, 'Plain'),
      ]),
      watches: [all, saved],
    );
    await tester.pumpWidget(
      PolarisApp(monitor: monitor, github: _GitHubFixture(), store: store),
    );
    await tester.pumpAndSettle();

    Finder inCard(String card, Finder finder) =>
        find.descendant(of: find.byKey(ValueKey(card)), matching: finder);
    const allCard = 'example/first~0';
    const savedCard = 'example/first#bug,iOS~0';

    // The rows show the saved tags; no reset x any more.
    expect(inCard(allCard, find.text('All labels')), findsOneWidget);
    expect(inCard(savedCard, find.text('bug')), findsOneWidget);
    expect(find.byKey(const ValueKey('tag-reset')), findsNothing);

    // A pill opens the tag list, like the tag icon.
    for (final (card, pill) in [
      (allCard, 'tag-pill-all'),
      (savedCard, 'tag-pill-iOS'),
    ]) {
      await tester.tap(inCard(card, find.byKey(ValueKey(pill))));
      await tester.pumpAndSettle();
      expect(find.text('Labels'), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();
    }
    // Nothing changed by tapping.
    expect(monitor.watches, [all, saved]);
    expect(store.watches, isEmpty);
  });

  testWidgets('Settings: refresh time, card height and chart counts', (
    tester,
  ) async {
    // Tall enough for every section below the status list.
    await tester.binding.setSurfaceSize(const Size(420, 1800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final store = _MemoryStore();
    final monitor = IssueMonitor(
      openIssues: (_) async => IssueSnapshot([
        for (var i = 1; i <= 5; i++)
          _issue(i, 'Issue $i', assignees: ['alice'], labels: ['S1']),
      ]),
      watches: [const IssueWatch.tagged('example/first')],
    );
    await tester.pumpWidget(
      PolarisApp(monitor: monitor, github: _GitHubFixture(), store: store),
    );
    await tester.pumpAndSettle();

    Future<void> tap(Finder finder) async {
      // Settings rows below the fold aren't built until scrolled to.
      if (find.byType(SettingsList).evaluate().isNotEmpty) {
        await tester.scrollUntilVisible(
          finder,
          100,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.ensureVisible(finder);
        await tester.pumpAndSettle();
      }
      await tester.tap(finder);
      await tester.pumpAndSettle();
    }

    final card = find.byKey(const ValueKey('example/first~0'));
    final defaultHeight = tester.getSize(card).height;
    // The header count and the bar label already show 5.
    final fivesBefore = find.text('5').evaluate().length;

    await tap(find.byTooltip('Settings'));
    expect(find.text('10m'), findsOneWidget);
    // Like Sirius: an About → Version row, and no Watches section.
    await tester.scrollUntilVisible(
      find.text('Version'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Version'), findsOneWidget);
    expect(find.text('Watches'), findsNothing);
    // Back to the top.
    await tester.scrollUntilVisible(
      find.byKey(const ValueKey('setting-theme')),
      -200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();

    await tap(find.byKey(const ValueKey('setting-refresh')));
    await tap(find.byKey(const ValueKey('refresh-30')));
    expect(monitor.interval, const Duration(minutes: 30));
    expect(store.viewSettings?.refreshMinutes, 30);

    await tap(find.byKey(const ValueKey('setting-refresh')));
    await tap(find.byKey(const ValueKey('refresh-0')));
    expect(monitor.interval, isNull);
    expect(monitor.nextAutoRefresh, isNull);
    expect(find.text('Disable'), findsOneWidget);

    // Appearance: System by default; Dark switches the whole app.
    await tester.scrollUntilVisible(
      find.byKey(const ValueKey('setting-theme')),
      -100,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('System'), findsOneWidget);
    await tap(find.byKey(const ValueKey('setting-theme')));
    await tap(find.byKey(const ValueKey('theme-dark')));
    expect(store.viewSettings?.themeMode, ThemeMode.dark);
    expect(
      Theme.of(tester.element(find.text('Setting'))).brightness,
      Brightness.dark,
    );
    await tap(find.byKey(const ValueKey('setting-theme')));
    await tap(find.byKey(const ValueKey('theme-light')));
    expect(
      Theme.of(tester.element(find.text('Setting'))).brightness,
      Brightness.light,
    );

    await tap(
      find.descendant(
        of: find.byKey(const ValueKey('setting-count')),
        matching: find.byWidgetPredicate(
          (widget) => widget is Switch || widget is CupertinoSwitch,
        ),
      ),
    );
    // On by default: the switch turns Chart Counts off.
    expect(store.viewSettings?.showCounts, isFalse);

    // Drag the slider to its right end: the tallest cards.
    final slider = find.byKey(const ValueKey('setting-card-height'));
    await tester.drag(slider, const Offset(400, 0));
    await tester.pumpAndSettle();
    expect(store.viewSettings?.cardHeight, ViewSettings.maxCardHeight);

    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.textContaining('Auto-refresh off'), findsOneWidget);
    expect(
      tester.getSize(card).height,
      defaultHeight + ViewSettings.maxCardHeight - 220,
    );
    // Counts off: the S1 segment's own 5 goes.
    expect(find.text('5').evaluate().length, fivesBefore - 1);
  });

  testWidgets('account row keeps its layout while the account loads', (
    tester,
  ) async {
    final user = Completer<GitHubUser>();
    final github = _SlowUserGitHub(user.future);
    final monitor = IssueMonitor(
      openIssues: (_) async => const IssueSnapshot([]),
      watches: const [],
    );
    await tester.pumpWidget(
      PolarisApp(monitor: monitor, github: github, store: _MemoryStore()),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Watches'));
    await tester.pumpAndSettle();

    // Loading: a same-size placeholder where the avatar will go.
    final placeholder = find.byKey(
      const ValueKey('account-avatar-placeholder'),
    );
    expect(tester.getSize(placeholder), const Size.square(32));
    final loadingTitle = tester.getTopLeft(find.text('GitHub CLI'));

    user.complete((login: 'example-user', avatarUrl: null));
    await tester.pumpAndSettle();
    expect(placeholder, findsNothing);
    expect(tester.getTopLeft(find.text('example-user')), loadingTitle);

    // Next visit: the cached account shows at once while it's rechecked.
    await tester.pageBack();
    await tester.pumpAndSettle();
    final recheck = Completer<GitHubUser>();
    github.user = recheck.future;
    await tester.tap(find.byTooltip('Watches'));
    await tester.pumpAndSettle();
    expect(placeholder, findsNothing);
    expect(find.text('example-user'), findsOneWidget);
    expect(find.text('Checking GitHub account…'), findsNothing);
    recheck.complete((login: 'example-user', avatarUrl: null));
    await tester.pumpAndSettle();
  });

  testWidgets('top bar: only the work counters show hover tooltips', (
    tester,
  ) async {
    final monitor = IssueMonitor(
      openIssues: (_) async =>
          IssueSnapshot([_issue(1, 'One', status: 'Todo')]),
      watches: [const IssueWatch.tagged('example/first')],
    );
    await tester.pumpWidget(
      PolarisApp(
        monitor: monitor,
        github: _GitHubFixture(),
        store: _MemoryStore(),
      ),
    );
    await tester.pumpAndSettle();

    for (final control in [
      find.byKey(const ValueKey('account-chip')),
      find.byType(RefreshControl),
    ]) {
      expect(
        find.ancestor(of: control, matching: find.byType(Tooltip)),
        findsNothing,
      );
    }
    expect(
      find.descendant(
        of: find.byType(RefreshControl),
        matching: find.byType(Tooltip),
      ),
      findsNothing,
    );
    // Inside the account pill, just the counters say what they count.
    expect(
      tester
          .widgetList<Tooltip>(
            find.descendant(
              of: find.byKey(const ValueKey('account-chip')),
              matching: find.byType(Tooltip),
            ),
          )
          .map((tooltip) => tooltip.message),
      // My PRs is off by default (Setting → Menu Bar).
      ['Assigned Issues', 'Action Required PRs', 'Mentions'],
    );
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    addTearDown(mouse.removePointer);
    await mouse.addPointer(location: Offset.zero);
    await mouse.moveTo(
      tester.getCenter(find.byKey(const ValueKey('work-actionPrs'))),
    );
    await tester.pump(const Duration(seconds: 2));
    expect(find.text('Action Required PRs'), findsOneWidget);
  });

  testWidgets('a mouse wheel or drag scrolls an overflowing tag row', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(320, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final monitor = IssueMonitor(
      openIssues: (_) async => IssueSnapshot([
        for (var i = 0; i < 12; i++)
          _issue(i, 'Issue $i', labels: ['long-tag-name-$i']),
      ]),
      // A card saved with far more tags than fit on its row.
      watches: [
        IssueWatch.tagged('example/first', {
          for (var i = 0; i < 12; i++) 'long-tag-name-$i',
        }),
      ],
    );
    await tester.pumpWidget(
      PolarisApp(
        monitor: monitor,
        github: _GitHubFixture(),
        store: _MemoryStore(),
      ),
    );
    await tester.pumpAndSettle();

    final row = find.byKey(const ValueKey('tag-pills'));
    ScrollPosition rowPosition() => tester
        .state<ScrollableState>(
          find.descendant(of: row, matching: find.byType(Scrollable)),
        )
        .position;
    final cardList = tester
        .state<ScrollableState>(find.byType(Scrollable).first)
        .position;
    expect(rowPosition().maxScrollExtent, greaterThan(0));
    expect(rowPosition().pixels, 0);

    // Vertical wheel over the row scrolls it sideways, not the card list.
    final mouse = TestPointer(1, PointerDeviceKind.mouse);
    await tester.sendEventToBinding(mouse.hover(tester.getCenter(row)));
    await tester.sendEventToBinding(mouse.scroll(const Offset(0, 60)));
    await tester.pump();
    expect(rowPosition().pixels, 60);
    expect(cardList.pixels, 0);

    // Dragging with the mouse scrolls it too.
    await tester.dragFrom(
      tester.getCenter(row),
      const Offset(-40, 0),
      kind: PointerDeviceKind.mouse,
    );
    await tester.pumpAndSettle();
    expect(rowPosition().pixels, greaterThan(60));
  });

  testWidgets('signed out: strip opens help; signing in refreshes by itself', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(420, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final github = _SignInGitHub();
    String? copied;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') {
          copied = (call.arguments as Map)['text'] as String;
        }
        return null;
      },
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );
    final monitor = IssueMonitor(
      openIssues: (_) async {
        if (!github.signedIn) {
          throw GitHubFailure.fromOutput(
            'To get started with GitHub CLI, please run:  gh auth login',
          );
        }
        return IssueSnapshot([_issue(1, 'One')]);
      },
      watches: [const IssueWatch.tagged('example/first')],
    );
    // Wide enough for the whole login in the test font.
    await tester.binding.setSurfaceSize(const Size(600, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      PolarisApp(monitor: monitor, github: github, store: _MemoryStore()),
    );
    await tester.pumpAndSettle();

    expect(find.text('Signed out · run gh auth login'), findsOneWidget);
    // The toolbar account pill asks to sign in and opens the same help.
    final chip = find.byKey(const ValueKey('account-chip'));
    expect(find.descendant(of: chip, matching: find.text('Sign in')), findsOne);
    await tester.tap(chip);
    await tester.pumpAndSettle();
    expect(find.text('Sign in to GitHub CLI'), findsOneWidget);
    await tester.tap(find.text('Close'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('refresh-warning')));
    await tester.pumpAndSettle();
    expect(find.text('Sign in to GitHub CLI'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('copy-gh auth login')));
    await tester.pump();
    expect(copied, 'gh auth login');
    await tester.tap(find.byKey(const ValueKey('help-open-terminal')));
    await tester.pump();
    expect(github.terminalOpened, isTrue);
    await tester.tap(find.text('Close'));
    await tester.pumpAndSettle();

    // Still signed out: the periodic check changes nothing.
    await tester.pump(const Duration(seconds: 30));
    await tester.pumpAndSettle();
    expect(find.text('Signed out · run gh auth login'), findsOneWidget);

    // Sign in from Terminal; the next check refreshes on its own.
    github.signedIn = true;
    await tester.pump(const Duration(seconds: 30));
    await tester.pumpAndSettle();
    expect(find.text('Signed out · run gh auth login'), findsNothing);
    expect(monitor.resultFor(const IssueWatch('example/first')).count, 1);
    expect(
      find.descendant(of: chip, matching: find.text('example-user')),
      findsOne,
    );
  });

  testWidgets('Always on Top: card menu, menu bar menu and Setting', (
    tester,
  ) async {
    const channel = MethodChannel('polaris/window');
    final onTop = <bool>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (
      call,
    ) async {
      if (call.method == 'setAlwaysOnTop') onTop.add(call.arguments as bool);
      return null;
    });
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        channel,
        null,
      ),
    );
    final store = _MemoryStore();
    final contextMenu = _FakeContextMenu();
    final monitor = IssueMonitor(
      openIssues: (_) async => IssueSnapshot([_issue(1, 'One')]),
      watches: [const IssueWatch.tagged('example/first')],
    );
    await tester.pumpWidget(
      PolarisApp(
        monitor: monitor,
        github: _GitHubFixture(),
        store: store,
        contextMenu: contextMenu,
      ),
    );
    await tester.pumpAndSettle();
    // Off at launch, and the window told so.
    expect(onTop, [false]);

    // Right-click a card: Always on Top, unchecked; picking it turns it on.
    final card = find.byKey(const ValueKey('example/first~0'));
    await tester.tap(card, buttons: kSecondaryButton);
    await tester.pumpAndSettle();
    expect(contextMenu.item('Always on Top').checked, isFalse);
    contextMenu.select('Always on Top');
    await tester.pumpAndSettle();
    expect(store.viewSettings?.alwaysOnTop, isTrue);
    expect(onTop.last, isTrue);
    await tester.tap(card, buttons: kSecondaryButton);
    await tester.pumpAndSettle();
    expect(contextMenu.item('Always on Top').checked, isTrue);

    // The menu bar item's menu flips it back.
    await tester.binding.defaultBinaryMessenger.handlePlatformMessage(
      channel.name,
      channel.codec.encodeMethodCall(const MethodCall('menuBarAlwaysOnTop')),
      (_) {},
    );
    await tester.pumpAndSettle();
    expect(store.viewSettings?.alwaysOnTop, isFalse);
    expect(onTop.last, isFalse);

    // Setting → General → Always on Top.
    await tester.tap(find.byTooltip('Settings'));
    await tester.pumpAndSettle();
    await tester.tap(
      find.descendant(
        of: find.byKey(const ValueKey('setting-always-on-top')),
        matching: find.byWidgetPredicate(
          (widget) => widget is Switch || widget is CupertinoSwitch,
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(store.viewSettings?.alwaysOnTop, isTrue);
    expect(onTop.last, isTrue);
  });

  testWidgets('Setting → Launch at Login follows macOS login items', (
    tester,
  ) async {
    const channel = MethodChannel('polaris/window');
    var loginItem = false;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (
      call,
    ) async {
      switch (call.method) {
        case 'launchAtLogin':
          return loginItem;
        case 'setLaunchAtLogin':
          return loginItem = call.arguments as bool;
      }
      return null;
    });
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        channel,
        null,
      ),
    );
    final store = _MemoryStore();
    await tester.pumpWidget(
      PolarisApp(
        monitor: IssueMonitor(
          openIssues: (_) async => IssueSnapshot([_issue(1, 'One')]),
          watches: [const IssueWatch.tagged('example/first')],
        ),
        github: _GitHubFixture(),
        store: store,
        contextMenu: _FakeContextMenu(),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Settings'));
    await tester.pumpAndSettle();
    final toggle = find.descendant(
      of: find.byKey(const ValueKey('setting-launch-at-login')),
      matching: find.byWidgetPredicate(
        (widget) => widget is Switch || widget is CupertinoSwitch,
      ),
    );
    expect(toggle, findsOneWidget);
    await tester.tap(toggle);
    await tester.pumpAndSettle();
    expect(loginItem, isTrue);
    await tester.tap(toggle);
    await tester.pumpAndSettle();
    expect(loginItem, isFalse);
  });

  testWidgets('Setting → About → Reset to Defaults, after asking', (
    tester,
  ) async {
    final store = _MemoryStore();
    await tester.pumpWidget(
      PolarisApp(
        monitor: IssueMonitor(
          openIssues: (_) async => IssueSnapshot([_issue(1, 'One')]),
          watches: [const IssueWatch.tagged('example/first')],
        ),
        github: _GitHubFixture(),
        store: store,
        contextMenu: _FakeContextMenu(),
        settings: const ViewSettings(
          themeMode: ThemeMode.dark,
          cardHeight: 300,
          notificationsOn: false,
          role: TeamRole.qa,
          skippedVersion: '9.9.9',
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Settings'));
    await tester.pumpAndSettle();
    final reset = find.byKey(const ValueKey('setting-reset'));
    await tester.scrollUntilVisible(
      reset,
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();

    // Cancel changes nothing.
    await tester.tap(reset);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(store.viewSettings, isNull);

    await tester.tap(reset);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('setting-reset-confirm')));
    await tester.pumpAndSettle();
    expect(
      store.viewSettings,
      const ViewSettings(role: TeamRole.qa, skippedVersion: '9.9.9'),
    );
    await tester.pumpAndSettle(const Duration(seconds: 5));
  });

  testWidgets(
    'Setting → Notifications → Show Test Badge asks for a sample badge',
    (tester) async {
      const channel = MethodChannel('polaris/window');
      final tests = <Object?>[];
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (
        call,
      ) async {
        if (call.method == 'testDockBadge') tests.add(call.arguments);
        return null;
      });
      addTearDown(
        () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          channel,
          null,
        ),
      );
      await tester.pumpWidget(
        PolarisApp(
          monitor: IssueMonitor(
            openIssues: (_) async => IssueSnapshot([_issue(1, 'One')]),
            watches: [const IssueWatch.tagged('example/first')],
          ),
          github: _GitHubFixture(),
          store: _MemoryStore(),
          contextMenu: _FakeContextMenu(),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Settings'));
      await tester.pumpAndSettle();
      final test = find.byKey(const ValueKey('setting-badge-test'));
      await tester.scrollUntilVisible(
        test,
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      await tester.tap(test);
      await tester.pump();
      expect(tests, [
        {'count': 8, 'seconds': 5.0},
      ]);
      expect(find.text('Look at the Dock icon'), findsOneWidget);
      await tester.pumpAndSettle(const Duration(seconds: 5));
    },
  );

  testWidgets('card menu Layout: Sirius heights', (tester) async {
    await tester.binding.setSurfaceSize(const Size(420, 700));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final store = _MemoryStore();
    final contextMenu = _FakeContextMenu();
    final monitor = IssueMonitor(
      openIssues: (_) async => IssueSnapshot([_issue(1, 'One')]),
      watches: [
        const IssueWatch.tagged('example/first'),
        const IssueWatch.tagged('example/second'),
      ],
    );
    await tester.pumpWidget(
      PolarisApp(
        monitor: monitor,
        github: _GitHubFixture(),
        store: store,
        contextMenu: contextMenu,
      ),
    );
    await tester.pumpAndSettle();

    final first = find.byKey(const ValueKey('example/first~0'));
    final second = find.byKey(const ValueKey('example/second~0'));
    Future<void> menu(String path) async {
      await tester.tap(first, buttons: kSecondaryButton);
      await tester.pumpAndSettle();
      contextMenu.select(path);
      await tester.pumpAndSettle();
    }

    await tester.tap(first, buttons: kSecondaryButton);
    expect(contextMenu.item('Layout/Normal').checked, isTrue);
    // Card height + its 4 px top and bottom margins.
    expect(tester.getSize(first).height, 220 + 8);

    await menu('Layout/Large');
    expect(tester.getSize(first).height, 300 + 8);
    expect(store.viewSettings?.cardHeight, 300);

    await menu('Layout/Tiny');
    expect(tester.getSize(first).height, 180 + 8);
    expect(second, findsOneWidget);
  });

  testWidgets('Open Issues Status row starts from the card it came from', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(420, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final github = _GitHubFixture();
    final monitor = IssueMonitor(
      openIssues: (_) async => IssueSnapshot([
        _issue(1, 'Todo one', assignees: ['alice'], status: 'Todo'),
        _issue(2, 'Todo two', assignees: ['bob'], status: 'Todo'),
        _issue(3, 'In the backlog', assignees: ['alice'], status: 'Backlog'),
        _issue(4, 'Under review', assignees: ['bob'], status: 'In review'),
      ]),
      watches: [const IssueWatch.tagged('example/first')],
    );
    await tester.pumpWidget(
      PolarisApp(
        monitor: monitor,
        github: github,
        store: _MemoryStore(),
        hiddenStatuses: const {'Backlog', 'In review'},
      ),
    );
    await tester.pumpAndSettle();

    final titles = ['Todo one', 'Todo two', 'In the backlog', 'Under review'];
    List<String> shown() => [
      for (final title in titles)
        if (find.text(title).evaluate().isNotEmpty) title,
    ];
    Future<void> tap(String key) async {
      await tester.tap(find.byKey(ValueKey(key)));
      await tester.pumpAndSettle();
    }

    // The card counts 2 (Todo); the page opens on the same 2 issues.
    expect(
      tester.widget<Text>(find.byKey(const ValueKey('card-total'))).data,
      '2',
    );
    await tester.tap(find.text('first'));
    await tester.pumpAndSettle();
    expect(shown(), ['Todo one', 'Todo two']);
    expect(find.text('2 / 4'), findsOneWidget);
    // Collapsed: the summary names the statuses carried over.
    expect(find.text('Status: Todo'), findsOneWidget);
    await tester.tap(find.text('Search on GitHub'));
    await tester.pumpAndSettle();
    expect(
      github.openedUrls.last.queryParameters['q'],
      allOf(contains('-status:"Backlog"'), contains('-status:"In review"')),
    );

    // Every status is a choice, with its count; more can be turned on.
    await tap('issue-filters-toggle');
    for (final (status, count) in [
      ('Backlog', '1'),
      ('Todo', '2'),
      ('In review', '1'),
    ]) {
      expect(
        find.descendant(
          of: find.byKey(ValueKey('issue-status-$status')),
          matching: find.text(count),
        ),
        findsOneWidget,
      );
    }
    // Off pills are grayed out; on pills keep their color.
    bool off(String status) => find
        .descendant(
          of: find.byKey(ValueKey('issue-status-$status')),
          matching: find.byKey(const ValueKey('filter-off')),
        )
        .evaluate()
        .isNotEmpty;
    expect(off('Backlog'), isTrue);
    expect(off('In review'), isTrue);
    expect(off('Todo'), isFalse);
    await tap('issue-status-In review');
    expect(shown(), ['Todo one', 'Todo two', 'Under review']);
    expect(find.text('3 / 4'), findsOneWidget);

    await tap('issue-statuses-all');
    expect(shown(), titles);
    expect(find.textContaining(' / 4'), findsNothing);

    // Status combines with People.
    await tap('issue-statuses-clear');
    await tap('issue-status-Backlog');
    expect(shown(), ['In the backlog']);
    await tap('issue-status-Todo');
    await tap('issue-persons-clear');
    await tap('issue-person-bob');
    expect(shown(), ['Todo two']);
    // People pills read as on / off too.
    bool personOff(String login) => find
        .descendant(
          of: find.byKey(ValueKey('issue-person-$login')),
          matching: find.byKey(const ValueKey('filter-off')),
        )
        .evaluate()
        .isNotEmpty;
    expect(personOff('alice'), isTrue);
    expect(personOff('bob'), isFalse);

    // The footer's "open issues" counts every status: no status filter.
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.textContaining('4 open issues'), findsOneWidget);
    await tester.tap(find.byTooltip('View all open issues'));
    await tester.pumpAndSettle();
    expect(shown(), titles);
    expect(find.textContaining(' / 4'), findsNothing);
  });

  testWidgets('Open Issues Tags row selects tags, with All and Clear', (
    tester,
  ) async {
    // Narrow window: the tags wrap so every one stays reachable.
    await tester.binding.setSurfaceSize(const Size(320, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final github = _GitHubFixture();
    var fetches = 0;
    final monitor = IssueMonitor(
      openIssues: (_) async => IssueSnapshot([
        if (++fetches > 0) _issue(1, 'Bug only', labels: ['bug']),
        _issue(2, 'Phone only', labels: ['iOS']),
        _issue(3, 'Both', labels: ['bug', 'iOS']),
        _issue(4, 'Plain'),
      ]),
      watches: [const IssueWatch.tagged('example/first')],
    );
    await tester.pumpWidget(
      PolarisApp(monitor: monitor, github: github, store: _MemoryStore()),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('first'));
    await tester.pumpAndSettle();
    // Filters start collapsed; open them.
    await tester.tap(find.byKey(const ValueKey('issue-filters-toggle')));
    await tester.pumpAndSettle();

    final titles = ['Bug only', 'Phone only', 'Both', 'Plain'];
    List<String> shown() => [
      for (final title in titles)
        if (find.text(title).evaluate().isNotEmpty) title,
    ];
    Future<void> tap(String key) async {
      await tester.tap(find.byKey(ValueKey(key)));
      await tester.pumpAndSettle();
    }

    expect(find.byKey(const ValueKey('issue-tags')), findsOneWidget);
    expect(tester.takeException(), isNull);
    // Each tag carries its issue count: bug and iOS are on 2 issues each,
    // "No labels" on 1.
    for (final (tag, count) in [('bug', '2'), ('iOS', '2'), ('', '1')]) {
      expect(
        find.descendant(
          of: find.byKey(ValueKey('issue-tag-$tag')),
          matching: find.text(count),
        ),
        findsOneWidget,
      );
    }
    expect(find.byTooltip('Select all labels'), findsOneWidget);
    expect(find.byTooltip('Unselect all labels'), findsOneWidget);
    expect(shown(), titles);

    // Unselect bug: issues that only have bug drop out.
    await tap('issue-tag-bug');
    expect(shown(), ['Phone only', 'Both', 'Plain']);

    await tap('issue-tags-clear');
    expect(shown(), isEmpty);

    await tap('issue-tag-iOS');
    expect(shown(), ['Phone only', 'Both']);
    // Filtered: "2 / 4" issues in the header.
    expect(find.text('2 / 4'), findsOneWidget);
    // Collapsed while filtering: a one-line summary with Reset.
    await tap('issue-filters-toggle');
    expect(find.byKey(const ValueKey('issue-tags')), findsNothing);
    expect(find.text('Labels: iOS'), findsOneWidget);
    await tap('issue-filters-toggle');
    await tester.tap(find.text('Search on GitHub'));
    await tester.pumpAndSettle();
    expect(
      github.openedUrls.last.queryParameters['q'],
      endsWith('label:"iOS"'),
    );

    await tap('issue-tags-all');
    expect(shown(), titles);
    expect(find.text('4 / 4'), findsNothing);

    // Reset from the collapsed summary clears every filter.
    await tap('issue-tags-clear');
    await tap('issue-filters-toggle');
    await tap('issue-filters-reset');
    expect(shown(), titles);
    expect(find.byKey(const ValueKey('issue-filters-summary')), findsNothing);
    await tap('issue-filters-toggle');

    // The header has no filter note, and a reload button.
    expect(find.textContaining('Filtered'), findsNothing);
    final before = fetches;
    await tap('issue-list-refresh');
    expect(fetches, before + 1);
  });

  testWidgets('repo search starts with the usual owner filled in', (
    tester,
  ) async {
    final monitor = IssueMonitor(
      openIssues: (_) async => const IssueSnapshot([]),
      watches: [
        const IssueWatch.tagged('example/first'),
        const IssueWatch.tagged('example/second'),
        const IssueWatch.tagged('someone/else'),
      ],
    );
    await tester.pumpWidget(
      PolarisApp(
        monitor: monitor,
        github: _GitHubFixture(),
        store: _MemoryStore(),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Watches'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Add Watch'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Repo'));
    await tester.pumpAndSettle();

    final field = tester.widget<TextField>(find.byType(TextField));
    expect(field.controller!.text, 'example/');
    expect(field.controller!.selection.baseOffset, 'example/'.length);
  });

  testWidgets('collapse and Layout changes animate the chart height', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(420, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final contextMenu = _FakeContextMenu();
    final monitor = IssueMonitor(
      openIssues: (_) async => IssueSnapshot([_issue(1, 'One')]),
      watches: [const IssueWatch.tagged('example/first')],
    );
    await tester.pumpWidget(
      PolarisApp(
        monitor: monitor,
        github: _GitHubFixture(),
        store: _MemoryStore(),
        contextMenu: contextMenu,
      ),
    );
    await tester.pumpAndSettle();

    final chart = find.byKey(const ValueKey('card-chart'));
    double height() => tester.getSize(chart).height;
    const full = 220.0 - 38 - 26 - 30; // card minus header, tags, footer

    expect(height(), full);
    await tester.tap(find.byIcon(Icons.keyboard_arrow_up));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(height(), allOf(greaterThan(0), lessThan(full)));
    await tester.pumpAndSettle();
    expect(height(), 0);

    await tester.tap(find.byIcon(Icons.keyboard_arrow_down));
    await tester.pumpAndSettle();
    expect(height(), full);

    // Layout → Large grows the card smoothly too.
    await tester.tap(
      find.byKey(const ValueKey('example/first~0')),
      buttons: kSecondaryButton,
    );
    contextMenu.select('Layout/Large');
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(height(), allOf(greaterThan(full), lessThan(full + 80)));
    await tester.pumpAndSettle();
    expect(height(), full + 80);
  });

  testWidgets('Open Issues shows status as the leading icon, like GitHub', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(600, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final monitor = IssueMonitor(
      openIssues: (_) async => IssueSnapshot([
        _issue(1, 'Planned', status: 'Todo'),
        _issue(2, 'Working', status: 'In progress'),
        _issue(3, 'Reviewing', status: 'In review'),
        _issue(4, 'Waiting', status: 'Backlog'),
        _issue(5, 'Untracked'),
      ]),
      watches: [const IssueWatch.tagged('example/first')],
    );
    await tester.pumpWidget(
      PolarisApp(
        monitor: monitor,
        github: _GitHubFixture(),
        store: _MemoryStore(),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('first'));
    await tester.pumpAndSettle();

    Finder icon(String kind) => find.byKey(ValueKey('status-icon-$kind'));
    expect(icon('todo'), findsOneWidget);
    expect(icon('inProgress'), findsOneWidget);
    expect(icon('inReview'), findsOneWidget);
    // Backlog and no status: the plain open-issue icon.
    expect(icon('open'), findsNWidgets(2));
    // No status pills in the rows any more; the name shows on hover.
    expect(find.text('Todo'), findsNothing);
    expect(find.byTooltip('In review'), findsOneWidget);
  });

  testWidgets('Open Issues People row: avatar, name and count per assignee', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(600, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final monitor = IssueMonitor(
      openIssues: (_) async => IssueSnapshot([
        _issue(1, 'Alice bug', assignees: ['pft-Alice'], labels: ['bug']),
        _issue(2, 'Alice phone', assignees: ['pft-Alice'], labels: ['iOS']),
        _issue(3, 'Bob bug', assignees: ['Bob'], labels: ['bug']),
        _issue(4, 'Nobody'),
      ]),
      watches: [const IssueWatch.tagged('example/first')],
    );
    await tester.pumpWidget(
      PolarisApp(
        monitor: monitor,
        github: _GitHubFixture(),
        store: _MemoryStore(),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('first'));
    await tester.pumpAndSettle();
    // Header: repo name and reload sit at the right end.
    final reload = tester.getRect(
      find.byKey(const ValueKey('issue-list-refresh')),
    );
    final repoName = tester.getRect(
      find.descendant(
        of: find.byType(Scaffold).last,
        matching: find.text('first'),
      ),
    );
    expect(reload.right, greaterThan(600 - 40));
    expect(reload.left - repoName.right, lessThan(12));

    // Filters start collapsed; open them.
    await tester.tap(find.byKey(const ValueKey('issue-filters-toggle')));
    await tester.pumpAndSettle();

    final titles = ['Alice bug', 'Alice phone', 'Bob bug', 'Nobody'];
    List<String> shown() => [
      for (final title in titles)
        if (find.text(title).evaluate().isNotEmpty) title,
    ];
    Future<void> tap(String key) async {
      await tester.tap(find.byKey(ValueKey(key)));
      await tester.pumpAndSettle();
    }

    final alice = find.byKey(const ValueKey('issue-person-pft-Alice'));
    // Avatar and count only; the name (without pft-) is a hover tooltip.
    expect(find.descendant(of: alice, matching: find.text('2')), findsOne);
    expect(
      find.descendant(of: alice, matching: find.text('Alice')),
      findsNothing,
    );
    expect(
      find.descendant(of: alice, matching: find.byTooltip('Alice')),
      findsOneWidget,
    );
    expect(find.text('Unassigned'), findsNothing);
    expect(find.byTooltip('Unassigned'), findsOneWidget);

    // Only Alice.
    await tap('issue-persons-clear');
    expect(shown(), isEmpty);
    await tap('issue-person-pft-Alice');
    expect(shown(), ['Alice bug', 'Alice phone']);

    // People and Tags together: Alice's bug issues.
    await tap('issue-tags-clear');
    await tap('issue-tag-bug');
    expect(shown(), ['Alice bug']);

    // Unassigned issues.
    await tap('issue-tags-all');
    await tap('issue-persons-clear');
    await tap('issue-person-');
    expect(shown(), ['Nobody']);

    await tap('issue-persons-all');
    expect(shown(), titles);
  });

  testWidgets("a card's count leaves out statuses hidden in the top bar", (
    tester,
  ) async {
    final monitor = IssueMonitor(
      openIssues: (_) async => IssueSnapshot([
        _issue(1, 'A', status: 'Todo'),
        _issue(2, 'B', status: 'Todo'),
        _issue(3, 'C', status: 'In review'),
      ]),
      watches: [const IssueWatch.tagged('example/first')],
    );
    await tester.pumpWidget(
      PolarisApp(
        monitor: monitor,
        github: _GitHubFixture(),
        store: _MemoryStore(),
        hiddenStatuses: const {'In review'},
      ),
    );
    await tester.pumpAndSettle();

    String count() =>
        tester.widget<Text>(find.byKey(const ValueKey('card-total'))).data!;
    expect(count(), '2');
  });

  testWidgets('all-repos page: a repo heading folds its issues away', (
    tester,
  ) async {
    final monitor = IssueMonitor(
      openIssues: (repository) async =>
          IssueSnapshot([_issue(1, 'Issue in $repository')]),
      watches: [
        const IssueWatch.tagged('example/first'),
        const IssueWatch.tagged('example/second'),
      ],
    );
    await tester.pumpWidget(
      PolarisApp(
        monitor: monitor,
        github: _GitHubFixture(),
        store: _MemoryStore(),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('View all open issues'));
    await tester.pumpAndSettle();

    final first = find.text('Issue in example/first');
    final second = find.text('Issue in example/second');
    expect(first, findsOneWidget);
    expect(second, findsOneWidget);

    final heading = find.byKey(const ValueKey('repo-header-example/first'));
    // The heading counts its issues.
    expect(find.descendant(of: heading, matching: find.text('1')), findsOne);
    await tester.tap(heading);
    await tester.pumpAndSettle();
    expect(first, findsNothing);
    expect(second, findsOneWidget);

    await tester.tap(heading);
    await tester.pumpAndSettle();
    expect(first, findsOneWidget);
  });

  testWidgets(
    'header badge counts unassigned issues and opens them on GitHub',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(320, 420));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final github = _GitHubFixture();
      final monitor = IssueMonitor(
        openIssues: (_) async => IssueSnapshot([
          _issue(1, 'Nobody yet', status: 'Todo'),
          _issue(2, 'Also nobody', status: 'Todo'),
          _issue(3, 'Taken', assignees: ['alice'], status: 'Todo'),
          // In Backlog, but unassigned issues count whatever their status.
          _issue(4, 'Waiting in backlog', status: 'Backlog'),
        ]),
        watches: [const IssueWatch.tagged('example/first')],
      );
      await tester.pumpWidget(
        PolarisApp(
          monitor: monitor,
          github: github,
          store: _MemoryStore(),
          settings: const ViewSettings(themeMode: ThemeMode.dark),
        ),
      );
      await tester.pumpAndSettle();

      final badge = find.byKey(const ValueKey('new-issues'));
      expect(_newIssues(3), findsOneWidget);
      // Just left of the header's issue count (3 Todo), on the same line.
      final total = tester.getRect(find.byKey(const ValueKey('card-total')));
      final bubble = tester.getRect(badge);
      expect(bubble.right, lessThanOrEqualTo(total.left));
      expect(total.left - bubble.right, lessThan(10));
      expect(bubble.center.dy, closeTo(total.center.dy, 1));

      // Its own tap, even a near miss above the small bubble: GitHub's
      // unassigned issues of every status, like the count.
      await tester.tapAt(Offset(bubble.center.dx, bubble.top + 3));
      await tester.pumpAndSettle();
      expect(github.openedUrls, hasLength(1));
      expect(github.openedUrls.last.path, '/example/first/issues');
      expect(
        github.openedUrls.last.queryParameters['q'],
        'is:issue is:open no:assignee',
      );
    },
  );

  testWidgets('toolbar role filter: RD / QA / PM / All by assignee team', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(320, 600));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final store = _MemoryStore();
    final github = _GitHubFixture()
      ..teams['perfect-corp/app-ap'] = {'rita'}
      ..teams['perfect-corp/app-ai'] = {'ray'}
      ..teams['perfect-corp/qa'] = {'quinn'}
      ..teams['perfect-corp/pm'] = {'pat'};
    final monitor = IssueMonitor(
      openIssues: (_) async => IssueSnapshot([
        _issue(1, 'A', assignees: ['Rita'], status: 'Todo'),
        _issue(2, 'B', assignees: ['ray'], status: 'In progress'),
        _issue(3, 'C', assignees: ['quinn'], status: 'In review'),
        _issue(4, 'D', assignees: ['pat', 'rita'], status: 'Backlog'),
        _issue(5, 'E', assignees: ['someone'], status: 'Todo'),
      ]),
      watches: [const IssueWatch.tagged('example/first')],
    );
    await tester.pumpWidget(
      PolarisApp(monitor: monitor, github: github, store: store),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);

    String summary() => tester
        .widget<Text>(find.byKey(const ValueKey('toolbar-role-summary')))
        .data!;
    String total() =>
        tester.widget<Text>(find.byKey(const ValueKey('card-total'))).data!;
    Future<void> tap(String key) async {
      // Menu items can be found twice (the menu and its layout copy).
      await tester.tap(find.byKey(ValueKey(key)).first);
      await tester.pumpAndSettle();
    }

    Future<void> pick(String role) async {
      await tap('toolbar-role-filter');
      await tap('toolbar-role-$role');
      // One click applies it and closes the menu.
      expect(find.byKey(const ValueKey('toolbar-role-RD')), findsNothing);
    }

    // Wide window: the role pill and refresh button hug the right edge.
    await tester.binding.setSurfaceSize(const Size(900, 600));
    await tester.pumpAndSettle();
    final pill = tester.getRect(
      find.byKey(const ValueKey('toolbar-role-filter')),
    );
    final refresh = tester.getRect(find.byIcon(Icons.refresh));
    expect(refresh.left - pill.right, lessThan(16));
    expect(900 - refresh.right, lessThan(24));
    await tester.binding.setSurfaceSize(const Size(320, 600));
    await tester.pumpAndSettle();

    // Default: All, every issue.
    expect(summary(), 'All');
    expect(total(), '5');

    // The menu: just the roles, no statuses.
    await tap('toolbar-role-filter');
    for (final role in ['RD', 'QA', 'PM', 'All']) {
      expect(find.byKey(ValueKey('toolbar-role-$role')), findsWidgets);
    }
    expect(find.byKey(const ValueKey('toolbar-status-Todo')), findsNothing);
    // A line between the roles and All.
    final pm = tester.getRect(
      find.byKey(const ValueKey('toolbar-role-PM')).first,
    );
    final allRow = tester.getRect(
      find.byKey(const ValueKey('toolbar-role-All')).first,
    );
    final lines = find.byType(Divider);
    expect(
      [
        for (var k = 0; k < lines.evaluate().length; k++)
          tester.getCenter(lines.at(k)).dy,
      ].any((y) => y > pm.bottom - 1 && y < allRow.top + 1),
      isTrue,
    );
    // Each role's open issues after its name; #4 (pat and rita) counts for
    // both RD and PM.
    for (final (role, count) in [
      ('RD', '3'),
      ('QA', '1'),
      ('PM', '1'),
      ('All', '5'),
    ]) {
      expect(
        tester
            .widget<Text>(
              find.byKey(ValueKey('toolbar-role-count-$role')).first,
            )
            .data,
        count,
        reason: role,
      );
    }
    // A click outside only closes the menu: the footer link under it
    // doesn't open the issue list.
    await tester.tap(
      find.byTooltip('View all open issues'),
      warnIfMissed: false,
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('toolbar-role-RD')), findsNothing);
    expect(find.text('Open Issues'), findsNothing);

    // RD = app-ap + app-ai: #1, #2 and #4 (pat and rita); bars for rita
    // and ray only.
    await pick('RD');
    expect(summary(), 'RD');
    expect(total(), '3');
    expect(store.viewSettings?.role, TeamRole.rd);
    expect(find.text('Rita'), findsOneWidget);
    expect(find.text('ray'), findsOneWidget);
    expect(find.text('pat'), findsNothing);
    expect(find.text('someone'), findsNothing);

    // Its GitHub links carry the role's people on this card, so GitHub
    // finds the same 3.
    await tester.tap(find.byKey(const ValueKey('card-total')));
    await tester.pumpAndSettle();
    expect(
      github.openedUrls.last.queryParameters['q'],
      endsWith('(assignee:ray OR assignee:Rita)'),
    );
    // RD's footer: S1 / S2 / S3, then Review and Backlog only.
    expect(find.text('Todo: 1'), findsNothing);
    expect(find.text('In progress: 1'), findsNothing);
    await tester.tap(find.text('Backlog: 1'));
    await tester.pumpAndSettle();
    expect(
      github.openedUrls.last.queryParameters['q'],
      allOf(
        contains('status:"Backlog"'),
        endsWith('(assignee:ray OR assignee:Rita)'),
      ),
    );

    // The card title's list starts on the same 3: People = RD's people.
    await tester.tap(find.text('first'));
    await tester.pumpAndSettle();
    expect(find.text('Open Issues'), findsOneWidget);
    expect(find.text('3 / 5'), findsOneWidget);
    for (final title in ['A', 'B', 'D']) {
      expect(find.text(title), findsOneWidget, reason: title);
    }
    expect(find.text('C'), findsNothing);
    await tester.tap(find.text('Search on GitHub'));
    await tester.pumpAndSettle();
    expect(
      github.openedUrls.last.queryParameters['q'],
      endsWith('(assignee:ray OR assignee:Rita)'),
    );
    await tester.pageBack();
    await tester.pumpAndSettle();

    await pick('QA');
    expect(total(), '1');
    await pick('PM');
    expect(total(), '1');
    expect(find.text('pat'), findsOneWidget);
    expect(find.text('Rita'), findsNothing);

    await pick('All');
    expect(summary(), 'All');
    expect(total(), '5');
    expect(store.viewSettings?.role, isNull);
  });

  testWidgets('Assignee check: status vs. assignee team, fixed in a batch', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(420, 700));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    // The fake GitHub: issues by number with their current assignees.
    final assigned = {
      1: ['alice'],
      2: <String>[],
      3: ['dave'],
      4: ['alice'],
      5: ['bob'],
      6: ['alice'],
      7: ['dave'],
    };
    // And their statuses.
    final statuses = {
      for (final number in [1, 2, 3, 5, 6]) number: 'In review',
      4: 'Todo',
      7: 'Todo',
    };
    final github =
        _ReassignGitHub(assigned, statuses: statuses, cannotAssign: {'zed'})
          // Setting -> QA team's default.
          ..teams['perfect-corp/qa'] = {'carol', 'dave', 'zed'};
    final monitor = IssueMonitor(
      openIssues: (_) async => IssueSnapshot([
        _issue(
          1,
          'Fixed login',
          assignees: assigned[1]!,
          status: statuses[1]!,
          author: 'carol',
        ),
        _issue(
          2,
          'Fixed crash',
          assignees: assigned[2]!,
          status: statuses[2]!,
          author: 'dave',
        ),
        _issue(
          3,
          'QA has it',
          assignees: assigned[3]!,
          status: statuses[3]!,
          author: 'carol',
        ),
        _issue(
          4,
          'Still todo',
          assignees: assigned[4]!,
          status: statuses[4]!,
          author: 'carol',
        ),
        _issue(
          5,
          'From outside',
          assignees: assigned[5]!,
          status: statuses[5]!,
          author: 'zed',
        ),
        _issue(
          6,
          'Opened by RD',
          assignees: assigned[6]!,
          status: statuses[6]!,
          author: 'bob',
        ),
        _issue(
          7,
          'QA on a todo',
          assignees: assigned[7]!,
          status: statuses[7]!,
          author: 'carol',
        ),
      ]),
      watches: [const IssueWatch.tagged('example/first')],
    );
    await tester.pumpWidget(
      PolarisApp(monitor: monitor, github: github, store: _MemoryStore()),
    );
    await tester.pumpAndSettle();
    Future<void> tap(String key) async {
      await tester.tap(find.byKey(ValueKey(key)));
      await tester.pumpAndSettle();
    }

    bool checked(int number) => tester
        .widget<Checkbox>(
          find.descendant(
            of: find.byKey(ValueKey('assignee-check-box-$number')),
            matching: find.byType(Checkbox),
          ),
        )
        .value!;

    // The tag row's right end counts them: #1, #2, #5 (In review, opened by
    // QA, nobody from QA assigned) and #7 (Todo, QA assigned); not #3 (QA
    // assigned), #4 (Todo, no QA) or #6 (opened by RD).
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('assignee-check')),
        matching: find.text('4'),
      ),
      findsOneWidget,
    );
    await tap('assignee-check');
    expect(find.text('Assignee check'), findsOneWidget);
    expect(
      find.text("first · Status doesn't match the assignee's team"),
      findsOneWidget,
    );
    for (final number in [1, 2, 5, 7]) {
      expect(checked(number), isTrue, reason: '#$number checked at first');
    }
    // #7 has only QA: nobody to hand it to, so only its status can change
    // (no choice).
    expect(find.text('Only QA assigned'), findsOneWidget);
    expect(
      find.byKey(const ValueKey('assignee-check-choice-7-assignees')),
      findsNothing,
    );
    // The others can change assignees (at first) or status.
    expect(
      find.byKey(const ValueKey('assignee-check-choice-1-status')),
      findsOneWidget,
    );
    expect(find.text('No QA assigned to verify'), findsNWidgets(3));
    expect(find.byKey(const ValueKey('assignee-check-issue-3')), findsNothing);
    expect(find.byKey(const ValueKey('assignee-check-issue-4')), findsNothing);
    expect(find.byKey(const ValueKey('assignee-check-issue-6')), findsNothing);
    expect(find.text('Fix (4)'), findsOneWidget);
    // Each row shows its project status.
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('assignee-check-status-1')),
        matching: find.text('In review'),
      ),
      findsOneWidget,
    );

    // People, in Open Issues' style: avatar pills with counts for who has
    // them now (#1 alice, #5 bob, #2 nobody); the batch follows the list.
    for (final (person, count) in [('alice', '1'), ('bob', '1'), ('', '1')]) {
      expect(
        find.descendant(
          of: find.byKey(ValueKey('issue-person-$person')),
          matching: find.text(count),
        ),
        findsOneWidget,
        reason: person,
      );
    }
    // Just the icon, no "People"; the list's All / None at the row's right.
    expect(find.text('People'), findsNothing);
    expect(
      tester.getRect(find.byKey(const ValueKey('assignee-check-all'))).left,
      greaterThan(
        tester.getRect(find.byKey(const ValueKey('issue-person-'))).right,
      ),
    );
    // No All · None here; tapping alice and "Unassigned" off leaves bob's #5.
    expect(find.byKey(const ValueKey('issue-persons-all')), findsNothing);
    expect(find.byKey(const ValueKey('issue-persons-clear')), findsNothing);
    await tap('issue-person-alice');
    await tap('issue-person-');
    expect(
      find.byKey(const ValueKey('assignee-check-issue-5')),
      findsOneWidget,
    );
    expect(find.byKey(const ValueKey('assignee-check-issue-1')), findsNothing);
    expect(find.byKey(const ValueKey('assignee-check-issue-2')), findsNothing);
    expect(find.text('Fix (2)'), findsOneWidget);
    // "Unassigned" back on shows #2 too; alice back on is everyone again.
    await tap('issue-person-');
    expect(
      find.byKey(const ValueKey('assignee-check-issue-2')),
      findsOneWidget,
    );
    expect(find.text('Fix (3)'), findsOneWidget);
    await tap('issue-person-alice');
    expect(find.text('Fix (4)'), findsOneWidget);

    await tap('assignee-check-none');
    expect(find.text('Fix (0)'), findsOneWidget);
    await tap('assignee-check-all');
    await tap('assignee-check-box-2');
    expect(checked(2), isFalse);
    expect(find.text('Fix (3)'), findsOneWidget);

    // #1 switched to its status: back to Todo, alice kept.
    await tap('assignee-check-choice-1-status');

    await tap('assignee-check-fix');
    // #5 went to its creator, #1 and #7 changed status; #2 stayed as it was.
    expect(
      [
        for (final (number, logins) in github.calls)
          '#$number → ${logins.join(',')}',
      ],
      ['#5 → zed'],
    );
    expect(
      [for (final (number, status) in github.statusCalls) '#$number → $status'],
      ['#1 → Todo', '#7 → In review'],
    );
    expect(assigned[1], ['alice']);
    expect(statuses[1], 'Todo');
    expect(assigned[2], isEmpty);
    // #1 and #7 are done and leave the list; #5's creator couldn't be
    // assigned.
    expect(find.byKey(const ValueKey('assignee-check-issue-1')), findsNothing);
    expect(find.byKey(const ValueKey('assignee-check-issue-7')), findsNothing);
    expect(
      find.byKey(const ValueKey('assignee-check-issue-5')),
      findsOneWidget,
    );
    expect(find.textContaining("couldn't assign zed"), findsOneWidget);
    expect(
      find.byKey(const ValueKey('assignee-check-issue-2')),
      findsOneWidget,
    );
    expect(checked(2), isFalse);
  });

  testWidgets('Setting -> Teams -> QA decides who gets issues back', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(420, 1600));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final store = _MemoryStore();
    final github =
        _ReassignGitHub({
            1: ['alice'],
          })
          ..teams['perfect-corp/qa'] = {'carol'}
          ..teams['example/testers'] = {'dave'}
          ..teams['example/more'] = {'erin'};
    final monitor = IssueMonitor(
      openIssues: (_) async => IssueSnapshot([
        _issue(
          1,
          'A',
          assignees: ['alice'],
          status: 'In review',
          author: 'carol',
        ),
        _issue(
          2,
          'B',
          assignees: ['alice'],
          status: 'In review',
          author: 'dave',
        ),
        _issue(
          3,
          'C',
          assignees: ['alice'],
          status: 'In review',
          author: 'erin',
        ),
      ]),
      watches: [const IssueWatch.tagged('example/first')],
    );
    await tester.pumpWidget(
      PolarisApp(monitor: monitor, github: github, store: store),
    );
    await tester.pumpAndSettle();
    Finder count(String n) => find.descendant(
      of: find.byKey(const ValueKey('assignee-check')),
      matching: find.text(n),
    );

    // Default team perfect-corp/qa: carol's #1.
    expect(count('1'), findsOneWidget);

    Future<void> setQaTeams(List<String> teams) async {
      await tester.tap(find.byTooltip('Settings'));
      await tester.pumpAndSettle();
      final qaRow = find.byKey(const ValueKey('setting-teams-qa'));
      await tester.ensureVisible(qaRow);
      await tester.pumpAndSettle();
      await tester.tap(qaRow);
      await tester.pumpAndSettle();
      // Remove every row, then add the new teams one by one.
      while (find.byTooltip('Remove').evaluate().isNotEmpty) {
        await tester.tap(find.byTooltip('Remove').first);
        await tester.pumpAndSettle();
      }
      for (final team in teams) {
        await tester.enterText(find.byKey(const ValueKey('teams-field')), team);
        await tester.tap(find.byKey(const ValueKey('teams-add')));
        await tester.pumpAndSettle();
        expect(find.byKey(ValueKey('teams-row-$team')), findsOneWidget);
      }
      await tester.tap(find.byKey(const ValueKey('teams-save')));
      await tester.pumpAndSettle();
      await tester.pageBack();
      await tester.pumpAndSettle();
    }

    // Every role is listed with its default teams.
    await tester.tap(find.byTooltip('Settings'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.byKey(const ValueKey('setting-teams-qa')),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    for (final role in ['rd', 'pm', 'qa']) {
      expect(find.byKey(ValueKey('setting-teams-$role')), findsOneWidget);
    }
    expect(find.textContaining('perfect-corp/app-ai'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();

    // The dialog lists each team on its own row and checks the format.
    await tester.tap(find.byTooltip('Settings'));
    await tester.pumpAndSettle();
    final qaRow = find.byKey(const ValueKey('setting-teams-qa'));
    await tester.scrollUntilVisible(
      qaRow,
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.ensureVisible(qaRow);
    await tester.pumpAndSettle();
    await tester.tap(qaRow);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('teams-row-perfect-corp/qa')), findsOne);
    await tester.enterText(find.byKey(const ValueKey('teams-field')), 'qa');
    await tester.tap(find.byKey(const ValueKey('teams-save')));
    await tester.pumpAndSettle();
    expect(find.textContaining("isn't organization/team"), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    await tester.pageBack();
    await tester.pumpAndSettle();

    // Two QA teams: dave's #2 and erin's #3.
    await setQaTeams(['example/testers', 'example/more']);
    expect(store.viewSettings?.teamsFor(TeamRole.qa), [
      'example/testers',
      'example/more',
    ]);
    expect(count('2'), findsOneWidget);

    // One of the teams can't be read: all or nothing, so no button.
    await setQaTeams(['example/testers', 'example/missing']);
    expect(find.byKey(const ValueKey('assignee-check')), findsNothing);
  });

  testWidgets('menu bar menu -> Check for Updates shows the same dialog', (
    tester,
  ) async {
    PackageInfo.setMockInitialValues(
      appName: 'Polaris',
      packageName: 'com.example.polaris',
      version: '1.1.0',
      buildNumber: '110',
      buildSignature: '',
    );
    final github = _GitHubFixture()
      ..release = (
        version: '1.2.0',
        tag: 'v1.2.0',
        url: Uri.parse(
          'https://github.com/example/polaris/releases/tag/v1.2.0',
        ),
      );
    final monitor = IssueMonitor(
      openIssues: (_) async => const IssueSnapshot([]),
      watches: [const IssueWatch.tagged('example/first')],
    );
    await tester.pumpWidget(
      PolarisApp(monitor: monitor, github: github, store: _MemoryStore()),
    );
    await tester.pumpAndSettle();
    const channel = MethodChannel('polaris/window');
    await tester.binding.defaultBinaryMessenger.handlePlatformMessage(
      channel.name,
      channel.codec.encodeMethodCall(const MethodCall('menuBarCheckUpdates')),
      (_) {},
    );
    await tester.pumpAndSettle();
    expect(find.text('Polaris 1.2.0 is available'), findsOneWidget);
    expect(find.byKey(const ValueKey('update-install')), findsOneWidget);
    await tester.tap(find.text('Later'));
    await tester.pumpAndSettle();
    expect(find.text('Polaris 1.2.0 is available'), findsNothing);
  });

  testWidgets('a newer release: asks after launch; Skip This Version sticks', (
    tester,
  ) async {
    PackageInfo.setMockInitialValues(
      appName: 'Polaris',
      packageName: 'com.example.polaris',
      version: '1.1.0',
      buildNumber: '110',
      buildSignature: '',
    );
    GitHubRelease release(String version) => (
      version: version,
      tag: 'v$version',
      url: Uri.parse(
        'https://github.com/example/polaris/releases/tag/v$version',
      ),
    );
    final github = _GitHubFixture()..release = release('1.2.0');
    final store = _MemoryStore();
    final monitor = IssueMonitor(
      openIssues: (_) async => const IssueSnapshot([]),
      watches: [const IssueWatch.tagged('example/first')],
    );
    await tester.pumpWidget(
      PolarisApp(monitor: monitor, github: github, store: store),
    );
    await tester.pumpAndSettle();
    expect(find.text('Polaris 1.2.0 is available'), findsNothing);

    // A few seconds after launch: asks.
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    expect(find.text('Polaris 1.2.0 is available'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('update-skip')));
    await tester.pumpAndSettle();
    expect(find.text('Polaris 1.2.0 is available'), findsNothing);
    expect(store.viewSettings?.skippedVersion, '1.2.0');

    // A day later, the same release: quiet.
    await tester.pump(const Duration(days: 1));
    await tester.pumpAndSettle();
    expect(find.text('Polaris 1.2.0 is available'), findsNothing);

    // Checking by hand still shows it.
    const channel = MethodChannel('polaris/window');
    await tester.binding.defaultBinaryMessenger.handlePlatformMessage(
      channel.name,
      channel.codec.encodeMethodCall(const MethodCall('menuBarCheckUpdates')),
      (_) {},
    );
    await tester.pumpAndSettle();
    expect(find.text('Polaris 1.2.0 is available'), findsOneWidget);
    await tester.tap(find.text('Later'));
    await tester.pumpAndSettle();

    // An even newer one: asks again.
    github.release = release('1.3.0');
    await tester.pump(const Duration(days: 1));
    await tester.pumpAndSettle();
    expect(find.text('Polaris 1.3.0 is available'), findsOneWidget);
    await tester.tap(find.text('Later'));
    await tester.pumpAndSettle();

    // Setting → About → Auto Update off: never asks.
    await tester.tap(find.byTooltip('Settings'));
    await tester.pumpAndSettle();
    final autoUpdate = find.byKey(const ValueKey('setting-auto-update'));
    await tester.scrollUntilVisible(
      autoUpdate,
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    await tester.tap(
      find.descendant(
        of: autoUpdate,
        matching: find.byWidgetPredicate(
          (widget) => widget is Switch || widget is CupertinoSwitch,
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(store.viewSettings?.autoUpdate, isFalse);
    github.release = release('1.4.0');
    await tester.pump(const Duration(days: 1));
    await tester.pumpAndSettle();
    expect(find.text('Polaris 1.4.0 is available'), findsNothing);
  });

  testWidgets('Setting -> Check for updates: install or open the release', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(420, 1600));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    PackageInfo.setMockInitialValues(
      appName: 'Polaris',
      packageName: 'com.example.polaris',
      version: '1.1.0',
      buildNumber: '110',
      buildSignature: '',
    );
    final github = _GitHubFixture()
      ..release = (
        version: '1.2.0',
        tag: 'v1.2.0',
        url: Uri.parse(
          'https://github.com/example/polaris/releases/tag/v1.2.0',
        ),
      );
    final monitor = IssueMonitor(
      openIssues: (_) async => const IssueSnapshot([]),
      watches: [const IssueWatch.tagged('example/first')],
    );
    await tester.pumpWidget(
      PolarisApp(monitor: monitor, github: github, store: _MemoryStore()),
    );
    await tester.pumpAndSettle();
    // The automatic check after launch asks first; not now.
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Later'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Settings'));
    await tester.pumpAndSettle();
    final row = find.byKey(const ValueKey('setting-check-update'));
    Future<void> check() async {
      await tester.scrollUntilVisible(
        row,
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.ensureVisible(row);
      await tester.pumpAndSettle();
      await tester.tap(row);
      await tester.pumpAndSettle();
    }

    // A newer release: say so, and open its page.
    await check();
    expect(find.text('Polaris 1.2.0 is available'), findsOneWidget);
    expect(find.textContaining('You have 1.1.0'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('update-open-release')));
    await tester.pumpAndSettle();
    expect(github.openedUrls.last.path, '/example/polaris/releases/tag/v1.2.0');

    // Install update: installs that release, then restarts Polaris.
    await check();
    await tester.tap(find.byKey(const ValueKey('update-install')));
    await tester.pumpAndSettle();
    expect(github.installed, ['1.2.0']);
    expect(github.relaunched, isTrue);

    // It fails: no restart; why, and the release page instead.
    github
      ..relaunched = false
      ..installFailure = const UpdateFailure(
        'Move Polaris.app to Applications, open it from there, then try again.',
      );
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Settings'));
    await tester.pumpAndSettle();
    await check();
    await tester.tap(find.byKey(const ValueKey('update-install')));
    await tester.pumpAndSettle();
    expect(github.relaunched, isFalse);
    expect(find.text("Couldn't install the update"), findsOneWidget);
    expect(
      find.textContaining('Move Polaris.app to Applications'),
      findsOneWidget,
    );
    await tester.tap(find.text('Open release page'));
    await tester.pumpAndSettle();
    expect(github.openedUrls.last.path, '/example/polaris/releases/tag/v1.2.0');

    // The same version: up to date.
    github.release = (
      version: '1.1.0',
      tag: 'v1.1.0',
      url: Uri.parse('https://github.com/example/polaris/releases/tag/v1.1.0'),
    );
    await check();
    expect(find.text('Up to date'), findsOneWidget);
    expect(find.text('Polaris 1.1.0 is the latest version.'), findsOneWidget);
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    expect(find.text('Up to date'), findsNothing);
  });
}

class _MemoryStore extends WatchStore {
  _MemoryStore() : super(File('unused-in-memory'));

  List<IssueWatch> watches = [];

  @override
  Future<void> save(List<IssueWatch> watches) async {
    this.watches = List.of(watches);
  }

  Set<String> hiddenStatuses = {};

  @override
  Future<void> saveHiddenStatuses(Set<String> hidden) async {
    hiddenStatuses = {...hidden};
  }

  ViewSettings? viewSettings;

  @override
  Future<void> saveViewSettings(ViewSettings settings) async {
    viewSettings = settings;
  }

  Map<String, Set<String>> seenWork = {};

  @override
  Future<Map<String, Set<String>>> loadSeenWork() async => {
    for (final MapEntry(:key, :value) in seenWork.entries) key: {...value},
  };

  @override
  Future<void> saveSeenWork(Map<String, Set<String>> seen) async {
    seenWork = {
      for (final MapEntry(:key, :value) in seen.entries) key: {...value},
    };
  }

  Map<String, Set<String>> seenUnassigned = {};

  @override
  Future<Map<String, Set<String>>> loadSeenUnassigned() async => {
    for (final MapEntry(:key, :value) in seenUnassigned.entries)
      key: {...value},
  };

  @override
  Future<void> saveSeenUnassigned(Map<String, Set<String>> seen) async {
    seenUnassigned = {
      for (final MapEntry(:key, :value) in seen.entries) key: {...value},
    };
  }
}

class _GitHubFixture extends GitHubIssues {
  final openedUrls = <Uri>[];

  @override
  Future<bool> openInBrowser(Uri url) async {
    openedUrls.add(url);
    return true;
  }

  @override
  Future<GitHubUser> currentUser() async =>
      (login: 'example-user', avatarUrl: null);

  @override
  Future<List<String>> repositories(String input) async => [
    'example/first',
    'example/second',
  ];

  @override
  Future<List<String>> assignees(String repository) async => [
    repository.endsWith('/first') ? 'first-user' : 'second-user',
  ];

  @override
  Future<List<String>> openStatuses(String repository) async => [
    repository.endsWith('/first') ? 'In review' : 'In progress',
  ];

  @override
  Future<List<RepoLabel>> labels(String repository) async => [
    (name: 'bug', color: 'd73a4a'),
    (name: 'iOS', color: '0e8a16'),
  ];

  /// QA team members by team; none unless a test sets them.
  final teams = <String, Set<String>>{};

  /// Polaris' latest release, for Check for updates.
  GitHubRelease release = (
    version: '1.0.0',
    tag: 'v1.0.0',
    url: Uri.parse('https://github.com/example/polaris/releases/tag/v1.0.0'),
  );

  @override
  Future<GitHubRelease> latestRelease(String repository) async => release;

  /// Install update: what was installed, whether Polaris restarted, and
  /// the failure to throw instead (if any).
  final installed = <String>[];
  var relaunched = false;
  Object? installFailure;

  @override
  Future<void> installRelease(GitHubRelease release) async {
    if (installFailure case final failure?) throw failure;
    installed.add(release.version);
  }

  @override
  Future<void> relaunch() async => relaunched = true;

  @override
  Future<Set<String>> teamMembers(String team) async => teams[team] ?? {};

  /// Search results by query, for the toolbar's work counters; none unless
  /// a test sets them.
  final searches = <String, Set<String>>{};

  /// The account's notifications "version": bumping it makes the next
  /// notifications check report a change.
  var notifications = 0;
  var notificationChecks = 0;

  @override
  Future<NotificationsCheck> notificationsChanged(String? etag) async {
    notificationChecks++;
    final current = 'v$notifications';
    return (
      changed: etag != current,
      etag: current,
      wait: const Duration(minutes: 1),
      unread: etag != current ? [...unread] : null,
    );
  }

  /// Unread notification threads; none unless a test sets them.
  final unread = <GitHubNotification>[];

  /// Latest comments by API address, for mentions.
  final comments = <String, GitHubComment>{};

  /// Threads marked read.
  final readThreads = <String>[];

  @override
  Future<GitHubComment> comment(String api) async =>
      comments[api] ?? (throw const GitHubFailure('missing'));

  @override
  Future<void> markThreadRead(String id) async {
    readThreads.add(id);
    unread.removeWhere((thread) => thread.id == id);
    notifications++;
  }

  @override
  Future<SearchResult> searchAll(List<String> queries) async {
    final ids = {for (final query in queries) ...?searches[query]};
    return (
      count: ids.length,
      ids: ids,
      items: <String, SearchItem>{
        for (final id in ids)
          id: (
            title: 'Item $id',
            url: Uri.https('github.com', '/example/repo/issues/1'),
            repository: 'example/repo',
            number: 1,
          ),
      },
    );
  }
}

GitHubIssue _issue(
  int number,
  String title, {
  List<String> assignees = const [],
  String? status,
  List<String> labels = const [],
  String? author,
}) => GitHubIssue.fromJson({
  'number': number,
  'title': title,
  'updated_at': '2026-12-23T09:41:53Z',
  'user': author == null ? null : {'login': author},
  'labels': [
    for (final name in labels) {'name': name},
  ],
  'assignees': [
    for (final login in assignees) {'login': login},
  ],
  'status': status == null ? null : {'name': status},
});

/// Records re-assignments and applies them to [assigned], the fake issues'
/// assignees, except for logins in [cannotAssign], which GitHub drops.
class _ReassignGitHub extends _GitHubFixture {
  _ReassignGitHub(
    this.assigned, {
    this.statuses = const {},
    this.cannotAssign = const {},
  });

  final Map<int, List<String>> assigned;

  /// The fake issues' statuses, changed by [setStatus].
  final Map<int, String> statuses;
  final Set<String> cannotAssign;
  final calls = <(int, List<String>)>[];
  final statusCalls = <(int, String)>[];

  @override
  Future<String?> setStatus(
    String repository,
    int number,
    String status,
  ) async {
    statusCalls.add((number, status));
    statuses[number] = status;
    return status;
  }

  @override
  Future<Set<String>> teamMembers(String team) async =>
      teams[team] ??
      (throw const GitHubFailure(
        'Not Found',
        summary: 'No access',
        problem: GitHubProblem.noAccess,
      ));

  @override
  Future<List<String>> setAssignees(
    String repository,
    int number,
    List<String> logins,
  ) async {
    calls.add((number, logins));
    final kept = [
      for (final login in logins)
        if (!cannotAssign.contains(login)) login,
    ];
    assigned[number] = kept;
    return kept;
  }
}

class _SlowUserGitHub extends _GitHubFixture {
  _SlowUserGitHub(this.user);

  Future<GitHubUser> user;

  @override
  Future<GitHubUser> currentUser() => user;
}

/// Stands in for the native right-click menu, which can't open in tests.
class _FakeContextMenu implements ContextMenu {
  List<ContextMenuItem?> items = [];

  List<String?> get labels => [for (final item in items) item?.label];

  @override
  void show(List<ContextMenuItem?> items) => this.items = items;

  /// [path] is a label, or "Submenu/Label" for a submenu entry.
  ContextMenuItem item(String path) {
    var level = items;
    late ContextMenuItem found;
    for (final label in path.split('/')) {
      found = level.firstWhere((item) => item?.label == label)!;
      level = found.submenu ?? const [];
    }
    return found;
  }

  void select(String path) => item(path).onSelected!();
}

/// gh that is signed out until the test signs in.
class _SignInGitHub extends _GitHubFixture {
  bool signedIn = false;
  bool terminalOpened = false;

  @override
  Future<GitHubUser> currentUser() async {
    if (!signedIn) {
      throw GitHubFailure.fromOutput('please run:  gh auth login');
    }
    return (login: 'example-user', avatarUrl: null);
  }

  @override
  Future<bool> openTerminal() async => terminalOpened = true;
}

/// The tag row's unassigned-issues badge showing [count].
Finder _newIssues(int count) => find.descendant(
  of: find.byKey(const ValueKey('new-issues')),
  matching: find.text('$count'),
);
