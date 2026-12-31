import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:polaris/github_issues.dart';
import 'package:polaris/widgets/label_filter_page.dart';

void main() {
  testWidgets('label page fits a narrow window and reports every change', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    const long = 'ycp-ai-agent-credit-deduction-with-a-very-long-name';
    Map<String, dynamic> issue(int number, List<String> labels) => {
      'number': number,
      'title': 'Issue $number',
      'state': 'open',
      'updated_at': '2026-12-01T00:00:00Z',
      'labels': [
        for (final label in labels) {'name': label, 'color': '0e8a16'},
      ],
    };
    final issues = IssueSnapshot.fromRepository([
      issue(1, [long, 'bug']),
      issue(2, ['bug']),
      issue(3, []),
    ]).issues;
    final changes = <Set<String>?>[];
    final opened = <String>[];

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => openTagList(
                context,
                repository: 'example/repo',
                issues: issues,
                selected: null,
                onChanged: changes.add,
                onOpenTag: opened.add,
              ),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    // The select-all checkbox: true = every tag, null = some, false = none.
    bool? allState() => tester
        .widget<Checkbox>(
          find.descendant(
            of: find.byKey(const ValueKey('label-all')),
            matching: find.byType(Checkbox),
          ),
        )
        .value;
    expect(find.text('repo'), findsOneWidget);
    expect(find.textContaining('Showing'), findsNothing);
    // Feature tags come first, then the basic ones (bug…) and No labels.
    double top(String key) => tester.getTopLeft(find.byKey(ValueKey(key))).dy;
    expect(top('tag-section-Features'), lessThan(top('label-toggle-$long')));
    expect(top('label-toggle-$long'), lessThan(top('tag-section-divider')));
    expect(top('tag-section-divider'), lessThan(top('tag-section-Basic')));
    expect(top('tag-section-Basic'), lessThan(top('label-toggle-bug')));
    expect(top('label-toggle-bug'), lessThan(top('label-toggle-')));
    expect(tagOptionsFor(issues).map((option) => option.name), [
      long,
      'bug',
      '',
    ]);
    expect(allState(), isTrue);
    final count = tester.getRect(
      find.descendant(
        of: find.byKey(const ValueKey('label-toggle-$long')),
        matching: find.text('1'),
      ),
    );
    expect(count.right, lessThanOrEqualTo(320));

    // Each row's ↗ opens that tag on GitHub; its checkbox stays as is.
    final openBug = find.byKey(const ValueKey('open-tag-bug'));
    expect(tester.getRect(openBug).right, lessThanOrEqualTo(320));
    await tester.tap(openBug);
    await tester.pump();
    expect(opened, ['bug']);
    expect(allState(), isTrue);

    // Changes are a draft until ✓; nothing is reported yet.
    await tester.tap(find.byKey(const ValueKey('label-all')));
    await tester.pump();
    expect(allState(), isFalse);
    final apply = find.byKey(const ValueKey('label-apply'));
    expect(tester.widget<IconButton>(apply).onPressed, isNull);

    await tester.tap(find.byKey(const ValueKey('label-toggle-bug')));
    await tester.pump();
    expect(allState(), isNull);

    // A partial selection: the all-checkbox selects everything again.
    await tester.tap(find.byKey(const ValueKey('label-all')));
    await tester.pump();
    expect(allState(), isTrue);
    await tester.tap(find.byKey(const ValueKey('label-toggle-$long')));
    await tester.pump();
    expect(changes, isEmpty);

    await tester.tap(apply);
    await tester.pumpAndSettle();
    expect(changes, [
      {'bug', ''},
    ]);
    expect(find.text('open'), findsOneWidget);

    // Back discards the draft.
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('label-all')));
    await tester.pump();
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(changes, hasLength(1));
  });
}
