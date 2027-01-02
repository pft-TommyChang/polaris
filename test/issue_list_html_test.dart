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
    expect(html, contains('<title>first · Open Issues</title>'));
    expect(html, isNot(contains('<h1>')));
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
  // The page's script parses and runs (Node, when installed), on either
  // tab.
  Future<String?> run(String html, String checks) async {
    final node = [
      '/opt/homebrew/bin/node',
      '/usr/local/bin/node',
    ].where((path) => File(path).existsSync()).firstOrNull;
    if (node == null) return null;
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
  getElementById: el, createElement: () => el(Math.random()),
  querySelectorAll: () => [], title: '' };
$script
$checks
console.log('ok');
''');
    final result = await Process.run(node, [file.path]);
    return '${result.stderr}${result.stdout}'.trim();
  }

  test('the script runs: issues', () async {
    final out = await run(
      issueListHtml(
        title: 'first · Open Issues',
        sections: [
          (
            watch: const IssueWatch('o/first'),
            issues: issues,
            cardLabels: null,
          ),
        ],
        people: {'alice'},
        tab: IssuePageTab.issues,
      ),
      '''
if (!els.list.innerHTML.includes('Issue 1 &lt;/script&gt;&lt;b&gt;')) throw new Error('no issue 1');
if (els.list.innerHTML.includes('Issue 2')) throw new Error('bob shown');
if (!els.list.innerHTML.includes('<span class="idx">1</span>')) throw new Error('no row number');
if (String(els.count.textContent) !== '1 / 3') throw new Error('count ' + els.count.textContent);
if (!decodeURIComponent(els.search.href).endsWith('(assignee:alice)')) throw new Error(els.search.href);
''',
    );
    if (out == null) return markTestSkipped('Node not installed');
    expect(out, 'ok');
  });

  test('the script runs: By Label & Assignee', () async {
    final out = await run(
      issueListHtml(
        title: 'first · Open Issues',
        sections: [
          (
            watch: const IssueWatch('o/first'),
            issues: IssueSnapshot.fromRepository([
              _issue(1, assignees: ['qa1'], labels: ['bug', 'ai-agent']),
              _issue(2, assignees: ['rd1', 'qa1'], labels: ['ai-agent']),
              _issue(3, assignees: ['other'], labels: ['S2']),
              _issue(4, labels: ['nobody']),
            ]).issues,
            cardLabels: null,
          ),
        ],
        teams: {'rd1': 'RD', 'qa1': 'QA'},
        tab: IssuePageTab.table,
      ),
      r'''
const t = els.list.innerHTML;
if (!t.includes('class="matrix"')) throw new Error('no table');
// People RD, QA, then the rest; bug and S2 are Basic.
const names = [...t.matchAll(/class="name">([^<]*)</g)].map(m => m[1]);
if (names.join() !== 'rd1,qa1,other') throw new Error('people ' + names);
const rows = [...t.matchAll(/class="pill"[^>]*>([^<]*)</g)].map(m => m[1]);
if (rows.join() !== 'ai-agent,nobody,No label') throw new Error('rows ' + rows);
// Every issue once in the grand total; cells search their person + label.
if (!t.includes('>4</a></td></tr></tbody>')) throw new Error('grand total');
const cell = decodeURIComponent(t.match(/href="([^"]*assignee%3Aqa1[^"]*ai-agent[^"]*)"/)[1]);
if (!cell.includes('assignee:qa1 label:"ai-agent"')) throw new Error(cell);
const none = decodeURIComponent(t.match(/href="([^"]*)"[^>]*><span class="pill"[^>]*>No label/)[1]);
if (!none.includes('-label:"ai-agent" -label:"nobody"')) throw new Error(none);
''',
    );
    if (out == null) return markTestSkipped('Node not installed');
    expect(out, 'ok');
  });

  test('the script runs: Summary per repo on the every-repo page', () async {
    final a = IssueSnapshot.fromRepository([
      _issue(1, assignees: ['rd1'], labels: ['ai-agent']),
    ]).issues;
    final b = IssueSnapshot.fromRepository([
      _issue(2, assignees: ['qa1'], labels: ['shorts']),
      _issue(3, assignees: ['qa1'], labels: ['shorts']),
    ]).issues;
    final out = await run(
      issueListHtml(
        title: 'Open Issues',
        sections: [
          (watch: const IssueWatch('o/a'), issues: a, cardLabels: null),
          (watch: const IssueWatch('o/b'), issues: b, cardLabels: null),
        ],
        teams: {'rd1': 'RD', 'qa1': 'QA'},
      ),
      r'''
const t = els.list.innerHTML;
const tables = t.split('class="matrix"').length - 1;
if (tables !== 2) throw new Error('tables ' + tables);
const heads = [...t.matchAll(/class="repo" data-repo="([^"]*)"/g)].map(m => m[1]);
if (heads.join() !== 'o/a,o/b') throw new Error('repos ' + heads);
// Each table searches its own repo.
const b = t.slice(t.indexOf('data-repo="o/b"'));
const link = decodeURIComponent(b.match(/href="([^"]*shorts[^"]*)"/)[1]);
if (!link.includes('repo:o/b') || link.includes('repo:o/a')) throw new Error(link);
if (!b.includes('>2</a></td></tr></tbody>')) throw new Error('o/b total');
''',
    );
    if (out == null) return markTestSkipped('Node not installed');
    expect(out, 'ok');
  });
}
