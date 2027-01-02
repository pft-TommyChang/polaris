import 'dart:convert';

import 'github_issues.dart';
import 'view_settings.dart';

/// One cell: how many issues, and the GitHub search listing them (null at
/// 0).
typedef LabelTableCell = ({int count, String? url});

/// One column of the labels-by-person table: a person, their team, and
/// their issues in all (the Total row; its search is the header's link).
typedef LabelTablePerson = ({
  String login,
  String? avatar,
  TeamRole? team,
  LabelTableCell total,
});

/// One row: a feature label (or No label: [label] null), a cell per
/// person, and its issues in all (the Total column; its search is the
/// label's link).
typedef LabelTableRow = ({
  String? label,
  String? color,
  List<LabelTableCell> cells,
  LabelTableCell total,
});

/// GitHub's search for the table's issues: [login]'s (null: anyone's),
/// with [label], or with none of [without] (No label).
typedef LabelTableUrl =
    Uri Function({String? login, String? label, Set<String>? without});

/// A card's issues as people × feature labels, written as a local HTML
/// page (see [toHtml]) and opened in the browser.
class LabelTable {
  const LabelTable({
    required this.title,
    this.subtitle = '',
    required this.people,
    required this.rows,
    required this.total,
  });

  /// [issues]: what the card counts (its labels and statuses applied), for
  /// everyone (every team). People are grouped RD, PM, QA, then the rest
  /// ([teams]: each role's logins, lowercase; null while unknown), each
  /// group busiest first. Rows: feature labels (Basic ones like bug, S1,
  /// ios left out), busiest first, then No label (none of those). Totals
  /// count each issue once (unassigned ones too, in the Total column).
  factory LabelTable.build({
    required String title,
    String subtitle = '',
    required List<GitHubIssue> issues,
    required Map<TeamRole, Set<String>?> teams,
    required LabelTableUrl urlFor,
  }) {
    const noLabel = '';
    final colors = <String, String>{};
    final avatars = <String, String>{};
    final counts = <String, Map<String, int>>{};
    final labelTotals = <String, int>{};
    final personTotals = <String, int>{};
    for (final issue in issues) {
      colors.addAll(issue.labelColors);
      avatars.addAll(issue.assigneeAvatars);
      final features = [
        for (final label in issue.labels)
          if (!isBasicTag(label)) label,
      ];
      final columns = features.isEmpty ? const [noLabel] : features;
      for (final login in issue.assignees) {
        final row = counts[login] ??= {};
        personTotals.update(login, (n) => n + 1, ifAbsent: () => 1);
        for (final column in columns) {
          row.update(column, (n) => n + 1, ifAbsent: () => 1);
        }
      }
      for (final column in columns) {
        labelTotals.update(column, (n) => n + 1, ifAbsent: () => 1);
      }
    }
    int busiest(Map<String, int> totals, String a, String b) {
      final byCount = totals[b]!.compareTo(totals[a]!);
      return byCount != 0
          ? byCount
          : a.toLowerCase().compareTo(b.toLowerCase());
    }

    const order = [TeamRole.rd, TeamRole.pm, TeamRole.qa];
    TeamRole? teamOf(String login) => order
        .where((role) => teams[role]?.contains(login.toLowerCase()) ?? false)
        .firstOrNull;
    int rank(TeamRole? team) =>
        team == null ? order.length : order.indexOf(team);
    final logins = counts.keys.toList()
      ..sort((a, b) {
        final byTeam = rank(teamOf(a)).compareTo(rank(teamOf(b)));
        return byTeam != 0 ? byTeam : busiest(personTotals, a, b);
      });
    final labels = labelTotals.keys.where((label) => label != noLabel).toList()
      ..sort((a, b) => busiest(labelTotals, a, b));
    final features = labels.toSet();
    LabelTableCell cell(int count, Uri Function() url) =>
        (count: count, url: count == 0 ? null : url().toString());
    Uri labelUrl(String label, {String? login}) => label == noLabel
        ? urlFor(login: login, without: features)
        : urlFor(login: login, label: label);
    return LabelTable(
      title: title,
      subtitle: subtitle,
      people: [
        for (final login in logins)
          (
            login: login,
            avatar: avatars[login],
            team: teamOf(login),
            total: cell(personTotals[login]!, () => urlFor(login: login)),
          ),
      ],
      rows: [
        for (final label in [
          ...labels,
          if (labelTotals.containsKey(noLabel)) noLabel,
        ])
          (
            label: label == noLabel ? null : label,
            color: colors[label],
            cells: [
              for (final login in logins)
                cell(
                  counts[login]?[label] ?? 0,
                  () => labelUrl(label, login: login),
                ),
            ],
            total: cell(labelTotals[label]!, () => labelUrl(label)),
          ),
      ],
      total: cell(issues.length, urlFor),
    );
  }

  final String title;

  /// Under the title: what's counted (the card's labels and statuses).
  final String subtitle;
  final List<LabelTablePerson> people;
  final List<LabelTableRow> rows;

  /// Every issue in the table (unassigned ones too), each once.
  final LabelTableCell total;

  /// A page of its own, light or [dark] at first (a button switches): the
  /// people across (team, avatar, name; tinted RD blue, PM purple, QA
  /// green), the labels down, a Total column
  /// and row; every count, person and label links to its issues on GitHub
  /// (0 dimmed, not a link).
  String toHtml({bool dark = false}) {
    const escape = HtmlEscape();
    String e(String text) => escape.convert(text);
    String teamClass(TeamRole? team) =>
        team == null ? '' : ' class="${team.name}"';
    // A link when there's something to open.
    String linked(String? url, String inner, {String cls = ''}) => url == null
        ? inner
        : '<a href="${e(url)}" target="_blank"'
              '${cls.isEmpty ? '' : ' class="$cls"'}>$inner</a>';
    String count(LabelTableCell cell) => cell.url == null
        ? '<span class="zero">0</span>'
        : linked(cell.url, '${cell.count}');
    // Colored like the Open Issues page's labels (GitHub's): solid in
    // light, a tint with lighter text in dark; gray without a color.
    String pill(LabelTableRow row) {
      var hex = row.label == null ? null : row.color;
      if (hex == null || hex.length != 6) hex = '8b949e';
      final value = int.tryParse(hex, radix: 16) ?? 0x8b949e;
      final r = value >> 16 & 0xff, g = value >> 8 & 0xff, b = value & 0xff;
      final light = (0.299 * r + 0.587 * g + 0.114 * b) > 150;
      int lift(int c) => c + 80 > 255 ? 255 : c + 80;
      return '<span class="pill" style="'
          '--light-bg:#$hex;--light-fg:${light ? '#1f2328' : '#fff'};'
          '--dark-bg:rgba($r,$g,$b,.18);'
          '--dark-fg:rgb(${lift(r)},${lift(g)},${lift(b)});'
          '--dark-border:rgba($r,$g,$b,.4)">'
          '${e(row.label ?? 'No label')}</span>';
    }

    final out = StringBuffer()
      ..writeln(
        '<!doctype html><html data-theme="${dark ? 'dark' : 'light'}">'
        '<head><meta charset="utf-8">',
      )
      ..writeln('<title>${e(title)}</title>')
      ..writeln('<style>$_css</style></head><body>')
      ..writeln(
        '<header><div><h1>${e(title)}</h1>'
        '${subtitle.isEmpty ? '' : '<p class="subtitle">${e(subtitle)}</p>'}'
        '</div><button id="theme" type="button" title="Light / Dark"></button>'
        '</header>',
      )
      ..writeln('<script>$_script</script>');
    if (people.isEmpty) {
      out.writeln('<p class="empty">No assigned issues</p></body></html>');
      return out.toString();
    }
    out.writeln('<table><thead><tr><th></th>');
    for (final person in people) {
      final avatar = switch (person.avatar) {
        null => '',
        final url =>
          '<img src="${e(url)}${url.contains('?') ? '&' : '?'}s=48" alt="">',
      };
      out.writeln(
        '<th${teamClass(person.team)} title="${e(person.login)}">'
        '${linked(person.total.url, '<div class="team">${e(person.team?.label ?? '')}</div>'
        '$avatar<div class="name">${e(shortLogin(person.login))}</div>', cls: 'person')}</th>',
      );
    }
    out.writeln('<th class="total">Total</th></tr></thead><tbody>');
    for (final row in rows) {
      out.write(
        '<tr><th class="label">${linked(row.total.url, pill(row), cls: 'tag')}</th>',
      );
      for (final (i, cell) in row.cells.indexed) {
        out.write('<td${teamClass(people[i].team)}>${count(cell)}</td>');
      }
      out.writeln('<td class="total">${count(row.total)}</td></tr>');
    }
    out.write('<tr class="total"><th class="label">Total</th>');
    for (final person in people) {
      out.write('<td${teamClass(person.team)}>${count(person.total)}</td>');
    }
    out.writeln(
      '<td class="total">${count(total)}</td></tr></tbody></table></body></html>',
    );
    return out.toString();
  }

  /// The Light / Dark button: flips the page's theme and its own label.
  static const _script = """
const root = document.documentElement, button = document.getElementById('theme');
const show = () => button.textContent =
  root.dataset.theme === 'dark' ? '\u2600\ufe0e Light' : '\u263e Dark';
button.onclick = () => {
  root.dataset.theme = root.dataset.theme === 'dark' ? 'light' : 'dark';
  show();
};
show();
""";

  static const _css = """
:root { color-scheme: light; --bg:#fff; --fg:#1f2328; --line:#d0d7de;
  --muted:#8c959f; --link:#0969da; --total:#f6f8fa;
  --rd:rgba(47,129,247,.06); --pm:rgba(163,113,247,.06);
  --qa:rgba(63,185,80,.06); }
:root[data-theme=dark] { color-scheme: dark; --bg:#0d1117; --fg:#e6edf3;
  --line:#3d444d; --muted:#6e7681; --link:#4493f8; --total:#151b23;
  --rd:rgba(47,129,247,.07); --pm:rgba(163,113,247,.07);
  --qa:rgba(63,185,80,.07); }
body { font: 13px -apple-system, BlinkMacSystemFont, sans-serif; margin: 20px;
  background: var(--bg); color: var(--fg); }
header { display: flex; align-items: flex-start; justify-content: space-between;
  gap: 16px; margin-bottom: 14px; max-width: 100%; }
h1 { font-size: 16px; font-weight: 600; margin: 0; }
.subtitle { color: var(--muted); margin: 4px 0 0; font-size: 12px; }
#theme { font: inherit; font-size: 12px; color: var(--fg); background: var(--total);
  border: 1px solid var(--line); border-radius: 6px; padding: 4px 10px; cursor: pointer; }
table { border-collapse: collapse; }
th, td { border: 1px solid var(--line); padding: 6px 10px; text-align: center; }
thead th { position: sticky; top: 0; background-color: var(--bg); font-weight: 600; }
thead th.rd, td.rd { background-image: linear-gradient(var(--rd), var(--rd)); }
thead th.pm, td.pm { background-image: linear-gradient(var(--pm), var(--pm)); }
thead th.qa, td.qa { background-image: linear-gradient(var(--qa), var(--qa)); }
th.total, td.total, tr.total td, tr.total th { background-color: var(--total);
  font-weight: 600; }
th.label { text-align: left; font-weight: normal; }
tr.total th.label { font-weight: 600; }
.team { font-size: 10px; color: var(--muted); height: 13px; }
img { width: 24px; height: 24px; border-radius: 50%; display: block; margin: 2px auto; }
.name { font-size: 11px; white-space: nowrap; }
.pill { display: inline-flex; align-items: center; height: 20px; padding: 0 7px;
  border-radius: 10px; font-size: 11px; font-weight: 500; white-space: nowrap;
  border: 1px solid transparent; background: var(--light-bg); color: var(--light-fg); }
:root[data-theme=dark] .pill { background: var(--dark-bg); color: var(--dark-fg);
  border-color: var(--dark-border); }
a { color: var(--link); font-weight: 600; text-decoration: none;
  font-variant-numeric: tabular-nums; }
a:hover { text-decoration: underline; }
a.person, a.tag { color: inherit; display: block; }
a.person:hover .name, a.tag:hover .pill { text-decoration: underline; }
a.tag:hover { text-decoration: none; }
.zero { color: var(--muted); }
.empty { color: var(--muted); }
""";
}
