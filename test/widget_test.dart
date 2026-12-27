import 'dart:io';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:polaris/github_issues.dart';
import 'package:polaris/issue_monitor.dart';
import 'package:polaris/main.dart';
import 'package:polaris/watch_store.dart';
import 'package:polaris/widgets/refresh_control.dart';
import 'package:polaris/widgets/status_style.dart';

void main() {
  testWidgets('shows the last update time beside the auto-refresh ring', (
    tester,
  ) async {
    final due = DateTime.now().add(const Duration(minutes: 5));
    final updated = due.subtract(const Duration(minutes: 13));
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: RefreshControl(
            nextAutoRefresh: due,
            lastRefresh: updated,
            refreshing: false,
            onRefresh: () {},
          ),
        ),
      ),
    );

    final ring = find.byType(CircularProgressIndicator);
    expect(tester.getSize(ring), const Size.square(26));
    expect(
      tester.widget<CircularProgressIndicator>(ring).value,
      closeTo(0.5, 0.01),
    );
    final time = MaterialLocalizations.of(tester.element(ring)).formatTimeOfDay(
      TimeOfDay.fromDateTime(updated),
      alwaysUse24HourFormat: true,
    );
    final nextTime = tester.getRect(find.text(time));
    final ringRect = tester.getRect(ring);
    expect(nextTime.right, lessThan(ringRect.left));
    expect(nextTime.center.dy, closeTo(ringRect.center.dy, 0.01));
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
            'Example issue for pft-AfraTsai',
            assignees: ['pft-AfraTsai'],
            status: 'Todo',
          ),
          _issue(
            43,
            'Example issue for pft-CarlWang',
            assignees: ['pft-CarlWang', 'pft-AfraTsai'],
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
      expect(find.text('YouCamPerfect'), findsOneWidget);
      expect(find.text(defaultRepository), findsNothing);
      expect(find.text('Review: 1'), findsOneWidget);
      expect(find.text('In review'), findsNothing);
      expect(find.text('GitHub Issue Monitor'), findsNothing);
      for (final label in [
        '1 repo · 3 open issues',
        'Refreshes every 10 min',
      ]) {
        final footerText = find.textContaining(label);
        final text = tester.widget<Text>(footerText);
        expect(text.maxLines, 1);
        expect(text.overflow, TextOverflow.ellipsis);
      }
      expect(find.text('AfraTsai'), findsOneWidget);
      expect(find.text('CarlWang'), findsOneWidget);

      final filter = find.byKey(const ValueKey('status-filter'));
      expect(
        find.descendant(of: filter, matching: find.text('All statuses')),
        findsOneWidget,
      );
      Finder item(String status) => find.byWidgetPredicate(
        (widget) =>
            widget is CheckboxMenuButton &&
            widget.key == ValueKey('status-toggle-$status'),
      );
      Future<void> closeMenu() async {
        await tester.tap(filter);
        await tester.pumpAndSettle();
        expect(item('Todo'), findsNothing);
      }

      Future<void> toggle(List<String> statuses) async {
        await tester.tap(filter);
        await tester.pumpAndSettle();
        for (final status in statuses) {
          // The menu stays open so several statuses can be toggled.
          await tester.tap(item(status));
          await tester.pumpAndSettle();
          expect(item(status), findsOneWidget);
        }
        await closeMenu();
      }

      Future<Map<String, bool>> checked() async {
        await tester.tap(filter);
        await tester.pumpAndSettle();
        final values = {
          for (final status in ['Todo', 'In review', ''])
            status: tester.widget<CheckboxMenuButton>(item(status)).value!,
        };
        await closeMenu();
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
      expect(
        find.descendant(of: filter, matching: find.text('Todo, No status')),
        findsOneWidget,
      );
      expect(find.text('CarlWang'), findsNothing);
      expect(find.text('New: 1'), findsOneWidget);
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
        expect(
          github.openedUrls.last.path,
          '/perfect-corp/YouCamPerfect/issues',
        );
        expect(
          github.openedUrls.last.queryParameters['q'],
          'is:issue is:open ${entry.value}',
        );
      }
      expect(await checked(), {'Todo': true, 'In review': false, '': true});
      expect(find.text('New: 1'), findsOneWidget);

      await toggle(['']);
      expect(await checked(), {'Todo': true, 'In review': false, '': false});
      expect(find.text('New: 1'), findsNothing);

      const member = IssueWatch(defaultRepository, 'pft-AfraTsai');
      final bar = tester.getRect(find.byKey(const ValueKey(member)));
      await tester.tapAt(Offset(bar.center.dx, bar.top + bar.height / 4));
      await tester.pumpAndSettle();
      expect(github.openedUrls.last.path, '/perfect-corp/YouCamPerfect/issues');
      expect(
        github.openedUrls.last.queryParameters['q'],
        'is:issue is:open assignee:pft-AfraTsai -status:"In review" has:status',
      );
      expect(github.openedUrls, hasLength(5));
      expect(find.text('Search on GitHub'), findsNothing);
      expect(find.text('AfraTsai'), findsOneWidget);

      await toggle(['Todo']);
      expect(find.text('All statuses hidden'), findsOneWidget);
      expect(
        find.descendant(of: filter, matching: find.text('No statuses')),
        findsOneWidget,
      );

      await toggle(['Todo', 'In review', '']);
      expect(find.text('CarlWang'), findsOneWidget);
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
      expect(find.text('2'), findsOneWidget); // Open count pill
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
        _issue(42, 'Todo', assignees: ['pft-AfraTsai'], status: 'Todo'),
        _issue(43, 'Review', assignees: ['pft-CarlWang'], status: 'In review'),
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

    final filter = find.byKey(const ValueKey('status-filter'));
    expect(
      find.descendant(of: filter, matching: find.text('Todo')),
      findsOneWidget,
    );
    expect(find.text('AfraTsai'), findsOneWidget);
    expect(find.text('CarlWang'), findsNothing);
  });

  testWidgets(
    'stacks issue statuses proportionally and highlights only the bar on hover',
    (tester) async {
      const member = IssueWatch(defaultRepository, 'pft-AfraTsai');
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
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer(location: Offset.zero);
      await mouse.moveTo(todo.center);
      await tester.pump();
      expect(segment('S1', hovered: true), findsOneWidget);
      expect(segment('S3', hovered: true), findsOneWidget);
      expect(find.textContaining('AfraTsai · 3 '), findsNothing);
      expect(
        find.descendant(of: bar, matching: find.text('AfraTsai')),
        findsOneWidget,
      );
      final tooltip = find.text('S1: 2 · S3: 1\nTodo: 2 · Review: 1');
      final initial = tester.getRect(tooltip);
      expect(initial.left, greaterThan(todo.center.dx));
      expect(initial.bottom, lessThan(todo.center.dy));

      final moved = todo.center + const Offset(16, 5);
      await mouse.moveTo(moved);
      await tester.pump();
      final movedTooltip = tester.getRect(tooltip);
      expect(movedTooltip.left - initial.left, closeTo(16, 0.01));
      expect(movedTooltip.top - initial.top, closeTo(5, 0.01));

      final rightEdge = Offset(tester.getRect(bar).right - 2, moved.dy);
      await mouse.moveTo(rightEdge);
      await tester.pump();
      expect(tester.getRect(tooltip).right, lessThan(rightEdge.dx));

      await mouse.removePointer();
      await tester.pumpAndSettle();
      expect(segment('Todo'), findsOneWidget);
      expect(tooltip, findsNothing);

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

  testWidgets('drops the surname before truncating a narrow member label', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(1300, 374));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    const member = IssueWatch(defaultRepository, 'pft-CarolynHsu');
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
      ),
    );
    await tester.pumpAndSettle();

    final bar = find.byKey(const ValueKey(member));
    final fullName = find.descendant(
      of: bar,
      matching: find.text('CarolynHsu'),
    );
    final total = find.descendant(of: bar, matching: find.text('5'));
    final width = tester.getSize(fullName).width + tester.getSize(total).width;
    final window = tester.getSize(find.byType(Scaffold));
    await tester.binding.setSurfaceSize(
      Size(
        window.width - tester.getSize(bar).width * 8 + (width + 1) * 8,
        window.height,
      ),
    );
    await tester.pumpAndSettle();

    expect(fullName, findsNothing);
    final givenName = find.descendant(of: bar, matching: find.text('Carolyn'));
    expect(givenName, findsOneWidget);
    expect(total, findsOneWidget);
  });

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

    await tap(find.byTooltip('Watch settings'));
    await tap(find.text('Add Watch'));
    await tap(find.text('Repo'));
    await tap(find.text('example/first'));
    await tap(find.text('Save'));

    expect(store.watches, [const IssueWatch.tagged('example/first')]);
    expect(find.text('first'), findsOneWidget);
    expect(find.text('All tags'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();

    expect(find.text('New: 1'), findsOneWidget);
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

    await tap(find.byTooltip('Watch settings'));
    expect(find.text('GitHub CLI · example-user'), findsOneWidget);
    await tap(find.text('Add Watch'));
    expect(find.text('Assignee (optional)'), findsNothing);
    expect(find.text('Status (optional)'), findsNothing);
    await tap(find.text('Repo'));
    await tap(find.text('example/first'));
    expect(find.text('All tags'), findsOneWidget);
    await tap(find.text('Tags'));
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
    expect(find.text('All tags'), findsOneWidget);
    await tap(find.text('Save'));

    expect(store.watches, [const IssueWatch.tagged('example/second')]);
    expect(find.text('All tags'), findsOneWidget);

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

    await tap(find.byTooltip('Watch settings'));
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

  testWidgets('tag row opens the tag list; right-click adds a repo-tag card', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(420, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final store = _MemoryStore();
    final monitor = IssueMonitor(
      openIssues: (_) async => IssueSnapshot([
        _issue(1, 'Bug', labels: ['bug']),
        _issue(2, 'Agent', labels: ['ai-agent']),
        _issue(3, 'Both', labels: ['bug', 'ai-agent']),
        _issue(4, 'Phone', labels: ['iOS']),
      ]),
      watches: [const IssueWatch.tagged('example/first')],
    );
    await tester.pumpWidget(
      PolarisApp(monitor: monitor, github: _GitHubFixture(), store: store),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('tag-filter')));
    await tester.pumpAndSettle();
    expect(
      tester.widget<Text>(find.byKey(const ValueKey('label-repo'))).data,
      'first',
    );

    // Toggles are a draft until ✓.
    await tester.tap(find.byKey(const ValueKey('label-all')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('label-toggle-bug')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('label-toggle-ai-agent')));
    await tester.pump();
    expect(monitor.watches, [const IssueWatch.tagged('example/first')]);

    // Right-click adds a card right away, even twice for the same tag.
    for (var i = 0; i < 2; i++) {
      await tester.tap(
        find.byKey(const ValueKey('label-toggle-ai-agent')),
        buttons: kSecondaryButton,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('add-tag-watch')));
      // Mid-toast: it fades out by itself after two seconds.
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
    }
    expect(find.text('Added card: first · ai-agent'), findsOneWidget);
    await tester.pumpAndSettle();
    expect(find.text('Added card: first · ai-agent'), findsNothing);
    expect(monitor.watches, [
      const IssueWatch.tagged('example/first'),
      const IssueWatch.tagged('example/first', {'ai-agent'}),
      const IssueWatch.tagged('example/first', {'ai-agent'}),
    ]);

    // ✓ applies the draft to the card the page was opened from.
    await tester.tap(find.byKey(const ValueKey('label-apply')));
    await tester.pumpAndSettle();
    expect(monitor.watches, [
      const IssueWatch.tagged('example/first', {'bug', 'ai-agent'}),
      const IssueWatch.tagged('example/first', {'ai-agent'}),
      const IssueWatch.tagged('example/first', {'ai-agent'}),
    ]);
    expect(store.watches, monitor.watches);
  });

  testWidgets('card right-click menu clones, adds by tags and removes', (
    tester,
  ) async {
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
    await tester.pumpWidget(
      PolarisApp(monitor: monitor, github: _GitHubFixture(), store: store),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('label-filter')), findsNothing);

    Future<void> menu(String item) async {
      await tester.tap(
        find.byKey(const ValueKey('example/first#iOS~0')),
        buttons: kSecondaryButton,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(ValueKey(item)));
      await tester.pumpAndSettle();
    }

    expect(find.byKey(const ValueKey('card-refresh')), findsNothing);
    await menu('card-clone');
    expect(monitor.watches, [
      const IssueWatch.tagged('example/first', {'iOS'}),
      const IssueWatch.tagged('example/first', {'iOS'}),
    ]);
    expect(store.watches, monitor.watches);
    expect(find.byKey(const ValueKey('example/first#iOS~1')), findsOneWidget);

    await menu('card-add-by-tags');
    expect(find.text('Add Card'), findsOneWidget);
    final add = find.byKey(const ValueKey('label-apply'));
    expect(tester.widget<IconButton>(add).onPressed, isNull);
    await tester.tap(find.byKey(const ValueKey('label-toggle-bug')));
    await tester.pump();
    await tester.tap(add);
    await tester.pumpAndSettle();
    expect(monitor.watches, [
      const IssueWatch.tagged('example/first', {'iOS'}),
      const IssueWatch.tagged('example/first', {'bug'}),
      const IssueWatch.tagged('example/first', {'iOS'}),
    ]);

    await menu('card-remove');
    expect(monitor.watches, [
      const IssueWatch.tagged('example/first', {'bug'}),
      const IssueWatch.tagged('example/first', {'iOS'}),
    ]);
    expect(store.watches, monitor.watches);
  });

  testWidgets('Remove shows a toast that fades out by itself', (tester) async {
    final monitor = IssueMonitor(
      openIssues: (_) async => const IssueSnapshot([]),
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
    await tester.tap(
      find.byKey(const ValueKey('example/first~0')),
      buttons: kSecondaryButton,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('card-remove')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));

    expect(find.text('Removed first · All tags'), findsOneWidget);
    expect(find.byType(SnackBar), findsNothing);
    expect(find.text('Undo'), findsNothing);

    await tester.pump(const Duration(seconds: 2));
    expect(find.text('Removed first · All tags'), findsNothing);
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
          assignees: ['pft-AfraTsai'],
          labels: ['ai-agent-credit'],
        ),
        _issue(2, 'Other', assignees: ['pft-AfraTsai'], labels: ['bug']),
      ]),
      watches: [
        const IssueWatch.tagged('example/first', {'ai-agent-credit'}),
      ],
    );
    await tester.pumpWidget(
      PolarisApp(monitor: monitor, github: github, store: _MemoryStore()),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.textContaining('AfraTsai'));
    await tester.pumpAndSettle();
    expect(
      github.openedUrls.single.queryParameters['q'],
      'is:issue is:open assignee:pft-AfraTsai label:"ai-agent-credit"',
    );
  });

  testWidgets('tag pills toggle for now only; x resets; icon opens the list', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(420, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final github = _GitHubFixture();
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
      PolarisApp(monitor: monitor, github: github, store: store),
    );
    await tester.pumpAndSettle();

    Finder inCard(String card, Finder finder) =>
        find.descendant(of: find.byKey(ValueKey(card)), matching: finder);
    String count(String card) => tester
        .widget<Text>(
          inCard(
            card,
            find.descendant(
              of: find.byKey(const ValueKey('card-count')),
              matching: find.byType(Text),
            ),
          ),
        )
        .data!;
    Future<void> tap(String card, String key) async {
      await tester.tap(inCard(card, find.byKey(ValueKey(key))));
      await tester.pumpAndSettle();
    }

    const allCard = 'example/first~0';
    const savedCard = 'example/first#bug,iOS~0';
    expect(count(allCard), '3');
    expect(
      inCard(allCard, find.byKey(const ValueKey('tag-reset'))),
      findsNothing,
    );

    // "All tags" expands into one pill per tag, counting the same.
    await tap(allCard, 'tag-pill-all');
    expect(inCard(allCard, find.text('bug')), findsOneWidget);
    expect(inCard(allCard, find.text('No labels')), findsOneWidget);
    expect(count(allCard), '3');

    // Turning bug off is temporary: counts and links change, saves don't.
    await tap(allCard, 'tag-pill-bug');
    expect(count(allCard), '2');
    await tap(allCard, 'card-count');
    expect(
      github.openedUrls.last.queryParameters['q'],
      'is:issue is:open (label:"iOS" OR no:label)',
    );
    expect(monitor.watches, [all, saved]);
    expect(store.watches, isEmpty);

    await tap(allCard, 'tag-reset');
    expect(count(allCard), '3');
    expect(
      inCard(allCard, find.byKey(const ValueKey('tag-pill-all'))),
      findsOneWidget,
    );

    // Saved tags toggle the same way.
    expect(count(savedCard), '2');
    await tap(savedCard, 'tag-pill-iOS');
    expect(count(savedCard), '1');
    await tap(savedCard, 'tag-reset');
    expect(count(savedCard), '2');

    // Only the filter icon opens the tag list.
    await tap(savedCard, 'tag-filter');
    expect(find.text('Tags'), findsOneWidget);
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
}

class _GitHubFixture extends GitHubIssues {
  final openedUrls = <Uri>[];

  @override
  Future<bool> openInBrowser(Uri url) async {
    openedUrls.add(url);
    return true;
  }

  @override
  Future<String> currentLogin() async => 'example-user';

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
}

GitHubIssue _issue(
  int number,
  String title, {
  List<String> assignees = const [],
  String? status,
  List<String> labels = const [],
}) => GitHubIssue.fromJson({
  'number': number,
  'title': title,
  'updated_at': '2026-12-23T09:41:53Z',
  'labels': [
    for (final name in labels) {'name': name},
  ],
  'assignees': [
    for (final login in assignees) {'login': login},
  ],
  'status': status == null ? null : {'name': status},
});
