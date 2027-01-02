import 'package:flutter_test/flutter_test.dart';
import 'package:polaris/github_issues.dart';
import 'package:polaris/label_table.dart';
import 'package:polaris/view_settings.dart';

Map<String, Object?> _issue(
  int number, {
  List<String> assignees = const [],
  List<String> labels = const [],
}) => {
  'number': number,
  'title': 'Issue $number',
  'updated_at': '2026-12-23T09:41:53Z',
  'labels': [
    for (final name in labels) {'name': name, 'color': 'a2eeef'},
  ],
  'state': 'open',
  'is_pull_request': false,
  'assignees': [
    for (final login in assignees) {'login': login},
  ],
  'status': null,
};

void main() {
  test('labels by person: teams RD, PM, QA, then the rest; No label', () {
    final issues = IssueSnapshot.fromRepository([
      _issue(1, assignees: ['qa1'], labels: ['bug', 'ai-agent']),
      _issue(2, assignees: ['rd1', 'qa1'], labels: ['ai-agent']),
      _issue(3, assignees: ['other'], labels: ['S2']),
      _issue(4, assignees: ['pm1'], labels: ['shorts', 'ai-agent']),
      _issue(5, labels: ['nobody']),
    ]).issues;
    final table = LabelTable.build(
      title: 'repo · Labels by Person',
      issues: issues,
      teams: {
        TeamRole.rd: {'rd1'},
        TeamRole.pm: {'pm1'},
        TeamRole.qa: {'qa1'},
      },
      urlFor: ({login, label, without}) => Uri.https('github.com', '/s', {
        'who': ?login,
        'label': ?label,
        if (without != null) 'without': (without.toList()..sort()).join(','),
      }),
    );
    expect(
      [for (final person in table.people) person.login],
      ['rd1', 'pm1', 'qa1', 'other'],
    );
    expect(table.people.last.team, isNull);
    // Feature labels busiest first (bug and S2 are Basic), then No label;
    // an unassigned issue's label gets a row too (only its Total counts).
    expect(
      [for (final row in table.rows) row.label],
      ['ai-agent', 'nobody', 'shorts', null],
    );
    expect([for (final cell in table.rows[1].cells) cell.count], [0, 0, 0, 0]);
    expect(table.rows[1].total.count, 1);
    // Totals: each issue once; the label's and person's links search just
    // it or them, the table's everything.
    expect(table.rows.first.total.count, 3);
    expect(table.rows.first.total.url, isNot(contains('who=')));
    expect([for (final p in table.people) p.total.count], [1, 1, 2, 1]);
    expect(table.people[2].total.url, contains('who=qa1'));
    expect(table.people[2].total.url, isNot(contains('label=')));
    expect(table.total.count, 5);
    final agent = table.rows.first.cells;
    expect([for (final cell in agent) cell.count], [1, 1, 2, 0]);
    expect(agent.last.url, isNull);
    expect(agent.first.url, contains('label=ai-agent'));
    // No label: other's S2-only issue, searched without the features.
    final none = table.rows.last.cells.last;
    expect(none.count, 1);
    expect(none.url, contains('without=ai-agent%2Cnobody%2Cshorts'));

    final html = table.toHtml(dark: true);
    expect(html, contains('<title>repo · Labels by Person</title>'));
    expect(html, contains('class="rd"'));
    expect(html, contains('<span class="zero">0</span>'));
    expect(html, contains('>No label</span>'));
    expect(html, contains('<th class="total">Total</th>'));
    expect(html, contains('class="person"'));
    expect(html, contains('class="tag"'));
    expect(html, contains('data-theme="dark"'));
    expect(html, contains('id="theme"'));
  });
}
