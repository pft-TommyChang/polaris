import 'dart:io';
import 'dart:ui' show PointerDeviceKind;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:polaris/github_issues.dart';
import 'package:polaris/issue_monitor.dart';
import 'package:polaris/main.dart';
import 'package:polaris/watch_store.dart';
import 'package:polaris/widgets/refresh_control.dart';
import 'package:polaris/widgets/status_style.dart';

void main() {
  testWidgets('shows the next refresh in a circular progress control', (
    tester,
  ) async {
    final due = DateTime.now().add(const Duration(minutes: 5));
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: RefreshControl(
            nextAutoRefresh: due,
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
    final time = MaterialLocalizations.of(
      tester.element(ring),
    ).formatTimeOfDay(TimeOfDay.fromDateTime(due), alwaysUse24HourFormat: true);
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
      await tester.pumpWidget(
        PolarisApp(monitor: monitor, github: github, store: _MemoryStore()),
      );
      await tester.pumpAndSettle();

      expect(find.text('All: 3'), findsNothing);
      expect(find.text('YouCamPerfect'), findsOneWidget);
      expect(find.text(defaultRepository), findsNothing);
      expect(find.text('Review'), findsOneWidget);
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

      final reviewToggle = find.byKey(
        const ValueKey('status-toggle-In review'),
      );
      final noStatusToggle = find.byKey(const ValueKey('status-toggle-'));
      final todoToggle = find.byKey(const ValueKey('status-toggle-Todo'));
      expect(
        tester.getSize(find.byType(RefreshControl)).height,
        lessThanOrEqualTo(tester.getSize(todoToggle).height),
      );
      expect(
        find.descendant(of: reviewToggle, matching: find.byType(Icon)),
        findsNothing,
      );
      final reviewLink = find.ancestor(
        of: find.text('Review 1'),
        matching: find.byType(InkWell),
      );
      expect(
        find.descendant(
          of: reviewLink,
          matching: find.byIcon(Icons.north_east),
        ),
        findsOneWidget,
      );
      await tester.tap(reviewToggle);
      await tester.pumpAndSettle();
      expect(tester.widget<StatusPill>(reviewToggle).enabled, isFalse);
      expect(tester.widget<StatusPill>(todoToggle).enabled, isTrue);
      expect(find.text('CarlWang'), findsNothing);
      expect(find.text('New 1'), findsOneWidget);
      expect(
        find.byKey(const ValueKey(IssueWatch(defaultRepository, ''))),
        findsNothing,
      );

      for (final entry in {
        'Todo 1': 'status:"Todo"',
        'Review 1': 'status:"In review"',
        'No status 1': 'no:status',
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
      expect(tester.widget<StatusPill>(reviewToggle).enabled, isFalse);
      expect(tester.widget<StatusPill>(noStatusToggle).enabled, isTrue);
      expect(tester.widget<StatusPill>(todoToggle).enabled, isTrue);
      expect(find.text('New 1'), findsOneWidget);

      await tester.tap(noStatusToggle);
      await tester.pumpAndSettle();
      expect(tester.widget<StatusPill>(noStatusToggle).enabled, isFalse);
      expect(tester.widget<StatusPill>(reviewToggle).enabled, isFalse);
      expect(find.text('New 1'), findsNothing);

      const member = IssueWatch(defaultRepository, 'pft-AfraTsai');
      final bar = tester.getRect(find.byKey(const ValueKey(member)));
      await tester.tapAt(Offset(bar.center.dx, bar.top + bar.height / 4));
      await tester.pumpAndSettle();
      expect(github.openedUrls.last.path, '/perfect-corp/YouCamPerfect/issues');
      expect(
        github.openedUrls.last.queryParameters['q'],
        'is:issue is:open assignee:pft-AfraTsai -status:"In review" has:status',
      );
      expect(github.openedUrls, hasLength(4));
      expect(find.text('Search on GitHub'), findsNothing);
      expect(find.text('AfraTsai'), findsOneWidget);

      await tester.tap(todoToggle);
      await tester.pumpAndSettle();
      expect(find.text('All statuses hidden'), findsOneWidget);

      for (final toggle in [todoToggle, reviewToggle, noStatusToggle]) {
        await tester.tap(toggle);
        await tester.pumpAndSettle();
      }
      expect(find.text('CarlWang'), findsOneWidget);
      expect(tester.widget<StatusPill>(reviewToggle).enabled, isTrue);
      expect(tester.widget<StatusPill>(noStatusToggle).enabled, isTrue);
      expect(tester.widget<StatusPill>(todoToggle).enabled, isTrue);
    },
  );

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
            assignees: [member.assignee!],
          ),
          _issue(
            42,
            'Second todo',
            status: 'Todo',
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
        final baseColor = status.colorFor(context);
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

      final todo = tester.getRect(segment('Todo'));
      final review = tester.getRect(segment('In review'));
      expect(todo.height, closeTo(review.height * 2, 0.01));
      expect(todo.top, closeTo(review.bottom, 0.01));

      final barTap = find.descendant(of: bar, matching: find.byType(InkWell));
      expect(tester.widget<InkWell>(barTap).hoverColor, Colors.transparent);
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer(location: Offset.zero);
      await mouse.moveTo(todo.center);
      await tester.pump();
      expect(segment('Todo', hovered: true), findsOneWidget);
      expect(segment('In review', hovered: true), findsOneWidget);
      expect(find.textContaining('AfraTsai · 3 '), findsNothing);
      expect(
        find.descendant(of: bar, matching: find.text('AfraTsai')),
        findsOneWidget,
      );
      final tooltip = find.text('Todo: 2 · Review: 1');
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

      expect(find.text('All statuses'), findsNothing);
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
    expect(tester.widget<Text>(givenName).overflow, TextOverflow.ellipsis);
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

    expect(store.watches, [const IssueWatch('example/first')]);
    expect(find.text('first'), findsOneWidget);
    expect(find.text('All open issues'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();

    expect(find.text('New 1'), findsOneWidget);
    await tap(find.byTooltip('View all open issues'));
    expect(find.text('Open Issues'), findsOneWidget);
    expect(find.text('#44  Unassigned open issue'), findsOneWidget);
    expect(find.text('#45  Assigned open issue'), findsOneWidget);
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
    await tap(find.text('Repo'));
    await tap(find.text('example/first'));
    await tap(find.text('Assignee (optional)'));
    await tap(find.text('first-user'));
    await tap(find.text('Status (optional)'));
    await tap(find.text('Review'));
    await tap(find.text('Save'));

    const saved = IssueWatch('example/first', 'first-user', 'In review');
    expect(store.watches, [saved]);
    expect(
      saved.url.queryParameters['q'],
      'is:issue is:open assignee:first-user status:"In review"',
    );
    expect(find.text('first-user · Review'), findsOneWidget);

    await tap(find.byTooltip('Edit watch'));
    await tap(find.text('Repo'));
    await tap(find.text('example/second'));
    final saveButton = tester.widget<FilledButton>(
      find.widgetWithText(FilledButton, 'Save'),
    );
    expect(saveButton.onPressed, isNotNull);
    expect(find.text('All assignees'), findsOneWidget);
    expect(find.text('All statuses'), findsOneWidget);
    await tap(find.text('Assignee (optional)'));
    await tap(find.text('second-user'));
    await tap(find.text('Status (optional)'));
    await tap(find.text('In progress'));
    await tap(find.text('Save'));

    expect(store.watches, [
      const IssueWatch('example/second', 'second-user', 'In progress'),
    ]);
    expect(find.text('second-user · In progress'), findsOneWidget);

    await tap(find.byTooltip('Delete watch'));
    expect(store.watches, isEmpty);
    expect(monitor.watches, isEmpty);
    expect(find.text('No watches yet.'), findsOneWidget);
  });
}

class _MemoryStore extends WatchStore {
  _MemoryStore() : super(File('unused-in-memory'));

  List<IssueWatch> watches = [];

  @override
  Future<void> save(List<IssueWatch> watches) async {
    this.watches = List.of(watches);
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
}

GitHubIssue _issue(
  int number,
  String title, {
  List<String> assignees = const [],
  String? status,
}) => GitHubIssue.fromJson({
  'number': number,
  'title': title,
  'updated_at': '2026-12-23T09:41:53Z',
  'labels': [],
  'assignees': [
    for (final login in assignees) {'login': login},
  ],
  'status': status == null ? null : {'name': status},
});
