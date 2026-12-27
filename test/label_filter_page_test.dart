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
    expect(find.text('Showing 3 of 3 issues'), findsOneWidget);
    final count = tester.getRect(
      find.descendant(
        of: find.byKey(const ValueKey('label-toggle-$long')),
        matching: find.text('1'),
      ),
    );
    expect(count.right, lessThanOrEqualTo(320));

    await tester.tap(find.byKey(const ValueKey('label-clear')));
    await tester.pump();
    expect(changes.last, isEmpty);
    expect(find.text('Showing 0 of 3 issues'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('label-toggle-bug')));
    await tester.pump();
    expect(changes.last, {'bug'});
    expect(find.text('Showing 2 of 3 issues'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('label-select-all')));
    await tester.pump();
    expect(changes.last, isNull);
    expect(find.text('Showing 3 of 3 issues'), findsOneWidget);
  });
}
