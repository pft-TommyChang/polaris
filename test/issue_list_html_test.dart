import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:polaris/github_issues.dart';
import 'package:polaris/issue_list_html.dart';

Map<String, Object?> _issue(
  int number, {
  List<String> assignees = const [],
  List<String> labels = const [],
  String? status,
}) => {
  'number': number,
  'title': 'Issue $number </script><b>',
  'created_at': '2026-12-0${number}T09:41:53Z',
  'updated_at': '2026-12-23T09:41:53Z',
  'labels': [
    for (final name in labels) {'name': name, 'color': 'a2eeef'},
  ],
  'state': 'open',
  'is_pull_request': false,
  'user': {'login': 'carol', 'avatar_url': 'https://a/carol?v=4'},
  'assignees': [
    for (final login in assignees) {'login': login},
  ],
  'status': status == null ? null : {'name': status},
};

/// The page's embedded data.
Map<String, dynamic> _data(String html) => jsonDecode(
  RegExp(
    r'<script type="application/json" id="data">(.*?)</script>',
    dotAll: true,
  ).firstMatch(html)!.group(1)!.replaceAll(r'<\/', '</'),
);

void main() {
  final issues = IssueSnapshot.fromRepository([
    _issue(1, assignees: ['alice'], labels: ['bug'], status: 'Todo'),
    _issue(2, assignees: ['bob'], status: 'In review'),
    _issue(3, labels: ['iOS']),
  ]).issues;

  test('one repo: its search, card labels, starting filters', () {
    final html = issueListHtml(
      title: 'first · Open Issues',
      sections: [
        (
          watch: const IssueWatch('o/first'),
          issues: issues,
          cardLabels: {'bug', 'iOS'},
        ),
      ],
      hiddenStatuses: {'In review'},
      people: {'alice'},
      dark: true,
    );
    expect(html, contains('data-theme="dark"'));
    expect(html, contains('<h1>first · Open Issues</h1>'));
    // A title can't close the data's <script> early.
    expect(html, isNot(contains('Issue 1 </script>')));
    final data = _data(html);
    expect(data['single'], isTrue);
    expect(data['base'], 'is:issue is:open');
    expect(data['searchPath'], 'https://github.com/o/first/issues');
    expect(data['cardLabels'], unorderedEquals(['bug', 'iOS']));
    expect(data['hidden'], ['In review']);
    expect(data['people'], ['alice']);
    final rows = (data['repos'] as List).single['issues'] as List;
    expect(rows, hasLength(3));
    Map<String, dynamic> row(int n) =>
        rows.firstWhere((row) => row['number'] == n) as Map<String, dynamic>;
    expect(row(1)['url'], 'https://github.com/o/first/issues/1');
    expect(row(1)['status'], 'Todo');
    expect(row(3)['status'], '');
    expect(row(1)['assignees'], [
      {'login': 'alice', 'avatar': null},
    ]);
  });

  test('every repo: one search across them, no card labels', () {
    final data = _data(
      issueListHtml(
        title: 'Open Issues',
        sections: [
          (watch: const IssueWatch('o/a'), issues: issues, cardLabels: null),
          (watch: const IssueWatch('o/b'), issues: const [], cardLabels: null),
        ],
      ),
    );
    expect(data['single'], isFalse);
    expect(data['base'], 'is:issue is:open repo:o/a repo:o/b');
    expect(data['searchPath'], 'https://github.com/issues');
    expect(data['scope'], '2 repos');
    expect(data['people'], isNull);
  });

  // The page's script parses and runs (Node, when installed).
  test('the script runs', () async {
    final node = [
      '/opt/homebrew/bin/node',
      '/usr/local/bin/node',
    ].where((path) => File(path).existsSync()).firstOrNull;
    if (node == null) return markTestSkipped('Node not installed');
    final html = issueListHtml(
      title: 'first · Open Issues',
      sections: [
        (watch: const IssueWatch('o/first'), issues: issues, cardLabels: null),
      ],
      people: {'alice'},
    );
    final script = RegExp(
      r'<script>(.*?)</script>',
      dotAll: true,
    ).firstMatch(html)!.group(1)!;
    final directory = await Directory.systemTemp.createTemp('polaris-page-');
    addTearDown(() => directory.delete(recursive: true));
    final file = File('${directory.path}/run.js');
    // A tiny fake DOM: enough for the script to render once.
    await file.writeAsString('''
const data = ${jsonEncode(_data(html))};
const els = {};
function el(id) {
  return els[id] ??= { id, textContent: id === 'data' ? JSON.stringify(data) : '',
    innerHTML: '', className: '', title: '', href: '', dataset: {}, style: {},
    children: [], append(c) { this.children.push(c); },
    replaceChildren() { this.children = []; },
    querySelector() { return el(Math.random()); },
    querySelectorAll() { return []; }, setAttribute() {} };
}
globalThis.document = { documentElement: { dataset: { theme: 'light' } },
  getElementById: el, createElement: () => el(Math.random()), title: '' };
$script
if (!els.list.innerHTML.includes('Issue 1 &lt;/script&gt;&lt;b&gt;')) throw new Error('no issue 1');
if (els.list.innerHTML.includes('Issue 2')) throw new Error('bob shown');
if (String(els.count.textContent) !== '1 / 3') throw new Error('count ' + els.count.textContent);
if (!decodeURIComponent(els.search.href).endsWith('(assignee:alice)')) throw new Error(els.search.href);
console.log('ok');
''');
    final result = await Process.run(node, [file.path]);
    expect(result.stderr, '');
    expect(result.stdout.toString().trim(), 'ok');
  });
}
