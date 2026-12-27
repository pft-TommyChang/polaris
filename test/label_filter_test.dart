import 'package:flutter_test/flutter_test.dart';
import 'package:polaris/github_issues.dart';

Map<String, dynamic> _issue(int number, List<String> labels) => {
  'number': number,
  'title': 'Issue $number',
  'state': 'open',
  'updated_at': '2026-12-01T00:00:00Z',
  'labels': [
    for (final label in labels) {'name': label, 'color': 'd73a4a'},
  ],
};

void main() {
  final snapshot = IssueSnapshot.fromRepository([
    _issue(1, ['bug', 'iOS']),
    _issue(2, ['bug', 'Android']),
    _issue(3, []),
  ]);
  List<int> numbers(IssueSnapshot s) =>
      [for (final issue in s.issues) issue.number]..sort();

  test('null keeps every issue', () {
    expect(numbers(snapshot.withLabels(null)), [1, 2, 3]);
  });

  test('keeps issues carrying any checked label', () {
    expect(numbers(snapshot.withLabels({'iOS'})), [1]);
    expect(numbers(snapshot.withLabels({'iOS', 'Android'})), [1, 2]);
  });

  test("'' matches unlabeled issues and an empty set clears all", () {
    expect(numbers(snapshot.withLabels({''})), [3]);
    expect(numbers(snapshot.withLabels({})), isEmpty);
  });

  test('reads label colors', () {
    expect(snapshot.issues.first.labelColors.values, everyElement('d73a4a'));
  });

  test('labelQuery matches withLabels on GitHub', () {
    expect(labelQuery(null), isNull);
    expect(labelQuery({'bug'}), 'label:"bug"');
    expect(labelQuery({'iOS', 'ai agent'}), 'label:"ai agent","iOS"');
    expect(labelQuery({''}), 'no:label');
    expect(labelQuery({'bug', ''}), '(label:"bug" OR no:label)');
    expect(
      withLabelQuery(
        Uri.https('github.com', '/o/r/issues', {'q': 'is:issue is:open'}),
        {'bug'},
      ).queryParameters['q'],
      'is:issue is:open label:"bug"',
    );
  });
}
