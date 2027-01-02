import 'dart:convert';

import 'github_issues.dart';

/// One repo's part of the Open Issues page: its watch (the search GitHub
/// runs), its issues (the card's labels already applied) and the card's
/// labels (kept in the single-repo search until the Labels row narrows it).
typedef IssueListSection = ({
  IssueWatch watch,
  List<GitHubIssue> issues,
  Set<String>? cardLabels,
});

/// Which tab the Open Issues page opens on.
enum IssuePageTab { issues, table }

/// The Open Issues page, a local HTML page for the browser with two tabs:
/// Summary (people across, grouped by [teams]: RD, PM, QA, then the rest;
/// feature labels down, Basic ones left out; Totals; each count a GitHub
/// search) and Issues (the list). [title] is the browser tab's. Both
/// follow the page's filters:
/// Status, Labels and People rows, always shown (tap a pill to
/// toggle it; All / None at the right), Reset and "n / total" while filtered,
/// each issue numbered in the order shown,
/// and Search on GitHub for the same issues. Starts with [hiddenStatuses]
/// off and, with [people] (the toolbar role's logins on these issues),
/// only them; light or [dark] at first, a button switches. A snapshot:
/// opening it again from Polaris shows the latest.
String issueListHtml({
  required String title,
  required List<IssueListSection> sections,
  Set<String> hiddenStatuses = const {},
  Set<String>? people,
  Map<String, String> teams = const {},
  IssuePageTab tab = IssuePageTab.table,
  bool dark = false,
}) {
  final single = sections.length == 1;
  final data = {
    'title': title,
    'scope': single
        ? sections.single.watch.repoName
        : '${sections.length} repos',
    'scopeTitle': [for (final s in sections) s.watch.repository].join('\n'),
    'single': single,
    // GitHub's search before the page's filters.
    'base': single
        ? sections.single.watch.url.queryParameters['q']
        : [
            'is:issue is:open',
            for (final s in sections) 'repo:${s.watch.repository}',
          ].join(' '),
    'searchPath': single
        ? 'https://github.com/${sections.single.watch.repository}/issues'
        : 'https://github.com/issues',
    'cardLabels': single ? sections.single.cardLabels?.toList() : null,
    'hidden': hiddenStatuses.toList(),
    'tab': tab.name,
    // Lowercase login → RD / PM / QA.
    'teams': teams,
    'basic': basicTags.toList(),
    'people': people?.toList(),
    'repos': [
      for (final s in sections)
        {
          'repository': s.watch.repository,
          'issues': [
            for (final issue in s.issues)
              {
                'number': issue.number,
                'title': issue.title,
                'url': issue.urlFor(s.watch.repository).toString(),
                'created': issue.createdAt.toUtc().toIso8601String(),
                'author': issue.author,
                'authorAvatar': issue.authorAvatar,
                'status': issue.status ?? '',
                'labels': [
                  for (final label in issue.labels)
                    {'name': label, 'color': issue.labelColors[label]},
                ],
                'assignees': [
                  for (final login in issue.assignees)
                    {'login': login, 'avatar': issue.assigneeAvatars[login]},
                ],
              },
          ],
        },
    ],
  };
  // Safe inside <script>: no "</script>" can close it early.
  final json = jsonEncode(data).replaceAll('</', r'<\/');
  final escape = const HtmlEscape().convert;
  return '''<!doctype html>
<html data-theme="${dark ? 'dark' : 'light'}"><head><meta charset="utf-8">
<title>${escape(title)}</title>
<style>$_css</style></head><body>
<div class="box">
  <div class="head">
    <button class="tab" data-tab="table" type="button">Summary</button>
    <button class="tab" data-tab="issues" type="button">Issues <span class="counter" id="count"></span></button>
    <button id="reset" type="button" class="link">Reset filters</button>
    <span class="spacer"></span>
    <span class="scope" id="scope"></span>
    <a id="search" class="button" target="_blank">↗ Search on GitHub</a>
    <button id="theme" type="button" class="button"></button>
  </div>
  <div id="rows"></div>
  <div id="list"></div>
</div>
<script type="application/json" id="data">$json</script>
<script>$_script</script>
</body></html>
''';
}

const _css = '''
:root { color-scheme: light; --bg:#fff; --fg:#1f2328; --muted:#59636e;
  --line:#d1d9e0; --head:#f6f8fa; --link:#0969da; --hover:#f6f8fa;
  --rd:rgba(47,129,247,.06); --pm:rgba(163,113,247,.06); --qa:rgba(63,185,80,.06); }
:root[data-theme=dark] { color-scheme: dark; --bg:#0d1117; --fg:#f0f6fc;
  --muted:#9198a1; --line:#3d444d; --head:#151b23; --link:#4493f8;
  --hover:#151b23;
  --rd:rgba(47,129,247,.07); --pm:rgba(163,113,247,.07); --qa:rgba(63,185,80,.07); }
* { box-sizing: border-box; }
body { margin: 0; padding: 20px 48px; background: var(--bg); color: var(--fg);
  font: 14px -apple-system, BlinkMacSystemFont, "Segoe UI", sans-serif; }
.box { border: 1px solid var(--line); border-radius: 6px; overflow: hidden;
  }
.head { display: flex; align-items: center; gap: 8px; padding: 4px 12px 0;
  background: var(--head); position: sticky; top: 0; z-index: 1; }
.tab { background: none; border: none; border-bottom: 2px solid transparent;
  padding: 6px 4px; margin-right: 10px; color: var(--muted); font-weight: 600;
  font-size: 14px; }
.tab:hover { color: var(--fg); }
.tab.on { color: var(--fg); border-bottom-color: #fd8c73; }
.matrix { overflow-x: auto; padding: 12px 16px 14px; border-top: 1px solid var(--line); }
.matrix table { border-collapse: collapse; font-size: 13px; }
.matrix th, .matrix td { border: 1px solid var(--line); padding: 6px 10px; text-align: center; }
.matrix thead th { font-weight: 600; }
.matrix .rd { background: var(--rd); }
.matrix .pm { background: var(--pm); }
.matrix .qa { background: var(--qa); }
.matrix th.group { font-size: 11px; letter-spacing: .04em; padding: 4px 8px; }
.matrix th.group .n { color: var(--muted); font-weight: normal; }

.matrix th.label, .matrix th.corner { position: sticky; left: 0; z-index: 1;
  background-color: var(--bg); }
.matrix th.corner { text-align: left; color: var(--muted); font-size: 11px;
  font-weight: normal; vertical-align: bottom; }
.matrix tbody tr:hover > * { box-shadow: inset 0 0 0 999px rgba(127,127,127,.10); }
/* The Total column is set apart; the Total row keeps each column's team
   tint, like the rows above it, just bold. */
.matrix th.total, .matrix td.total { background-color: var(--head); font-weight: 600; }
.matrix tr.total td, .matrix tr.total th { font-weight: 600; }

.matrix th.label { text-align: left; font-weight: normal; }
.matrix tr.total th.label { font-weight: 600; }
.matrix .team { font-size: 10px; color: var(--muted); height: 13px; }
.matrix img { width: 24px; height: 24px; border-radius: 50%; display: block; margin: 2px auto; }
.matrix .name { font-size: 10px; font-weight: normal; white-space: nowrap; }
.matrix a { color: var(--link); font-weight: 600; text-decoration: none;
  font-variant-numeric: tabular-nums; }
.matrix a:hover { text-decoration: underline; }
.matrix a.person, .matrix a.tag { color: inherit; display: block; }
.matrix a.person:hover .name { text-decoration: underline; }
.matrix .zero { color: var(--muted); opacity: .45; }
.counter { font-size: 12px; padding: 1px 7px; border-radius: 10px;
  background: rgba(129,139,152,.2); }
.spacer { flex: 1; }
.scope { color: var(--muted); font-size: 13px; }
button { font: inherit; cursor: pointer; }
.link { background: none; border: none; color: var(--muted); font-size: 12px;
  padding: 2px 6px; border-radius: 12px; }
.link.active { color: var(--link); }
.link .n { background: color-mix(in srgb, var(--link) 20%, transparent);
  color: var(--link); border-radius: 8px; padding: 0 5px; font-size: 10px; }
.button { font-size: 12px; color: var(--fg); background: var(--bg);
  border: 1px solid var(--line); border-radius: 6px; padding: 3px 10px;
  text-decoration: none; white-space: nowrap; }
.button:hover { background: var(--hover); }
.row { display: flex; gap: 10px; padding: 6px 10px 6px 12px;
  background: var(--head); border-top: 1px solid var(--line); }
.row .title { min-width: 56px; line-height: 23px; color: var(--muted);
  font-size: 12px; font-weight: 600; }
.pills { flex: 1; display: flex; flex-wrap: wrap; gap: 4px; padding-top: 2px; }
.row .actions { white-space: nowrap; line-height: 23px; color: var(--muted);
  font-size: 11px; }
.row .actions button { background: none; border: none; padding: 0 3px;
  color: var(--link); font-size: 11px; }
.row .actions button:disabled { color: var(--muted); opacity: .4; cursor: default; }
.row .actions { text-align: right; }
.row .groups { display: flex; gap: 4px; justify-content: flex-end; margin-top: 2px; }
.row .groups button.group { border: 1px solid var(--line); border-radius: 10px;
  padding: 0 8px; line-height: 18px; font-size: 11px; color: var(--fg); }
.row .groups button.group:hover:not(:disabled) { border-color: var(--link); }
.row .groups button.group.on { background: var(--link); border-color: var(--link); color: #fff; }
#reset { color: var(--link); }
#reset[hidden] { display: none; }
.pill { display: inline-flex; align-items: center; gap: 4px; height: 20px;
  padding: 0 7px; border-radius: 10px; font-size: 11px; font-weight: 500;
  border: 1px solid transparent; white-space: nowrap; }
/* Off: one look for every pill, whatever its color (graying each color
   left light ones pale and dark ones dark). */
button.pill.off { background: transparent !important; color: var(--muted) !important;
  border-color: var(--line) !important; opacity: .6; }
button.pill.off img { filter: grayscale(1); opacity: .6; }
button.pill.off:hover { opacity: .9; }
.pill .c { opacity: .8; font-size: 10px; }
.pill img { width: 14px; height: 14px; border-radius: 50%; }
/* A status ring inside a pill takes the pill's text color, so it shows on
   any fill. */
.pill svg [stroke]:not([stroke=none]) { stroke: currentColor; }
.pill svg [fill]:not([fill=none]) { fill: currentColor; }
.repo { display: flex; align-items: center; gap: 6px; padding: 7px 14px 7px 8px;
  background: var(--head); border-top: 1px solid var(--line); cursor: pointer;
  font-weight: 600; font-size: 13px; }
.issue { display: flex; gap: 8px; padding: 10px 14px;
  border-top: 1px solid var(--line); color: inherit; text-decoration: none; }
.issue:hover { background: var(--hover); }
.issue:hover .t { color: var(--link); }
.issue svg { flex: none; margin-top: 3px; }
.issue .idx { flex: none; min-width: 2.2em; margin-top: 1px; text-align: right;
  color: var(--muted); font-size: 13px; font-variant-numeric: tabular-nums; }
.issue .body { flex: 1; min-width: 0; }
.issue .t { font-size: 15px; font-weight: 600; line-height: 1.35; }
.issue .meta { color: var(--muted); font-size: 12px; margin-top: 3px;
  display: flex; align-items: center; gap: 4px; flex-wrap: wrap; }
.issue .meta img { width: 16px; height: 16px; border-radius: 50%; }
.issue .labels { display: flex; flex-wrap: wrap; gap: 4px; margin-top: 6px; }
.issue .meta.unassigned { color: #cf222e; }
.avatars { display: flex; flex: none; margin-top: 2px; }
.avatars img { width: 20px; height: 20px; border-radius: 50%;
  border: 1.5px solid var(--bg); margin-left: -8px; }
.avatars img:first-child { margin-left: 0; }
.empty { padding: 40px; text-align: center; color: var(--muted);
  border-top: 1px solid var(--line); }
''';

const _script = r'''
const D = JSON.parse(document.getElementById('data').textContent);
const root = document.documentElement;
const esc = s => String(s ?? '').replace(/[&<>"']/g,
  c => ({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'}[c]));
const PROJECT = ['draft', 'backlog', 'todo', 'in progress', 'in review'];
const STATUS_HEX = {backlog:'1f6feb', todo:'2da44e', 'in progress':'d4a72c',
  'in review':'fb8f44', done:'8250df'};
const statusHex = s => STATUS_HEX[s.toLowerCase()] || '8b949e';
const dark = () => root.dataset.theme === 'dark';
// A label-style pill's colors for a hex, like GitHub's labels.
function pillStyle(hex) {
  if (!hex || hex.length !== 6) hex = '8b949e';
  const n = parseInt(hex, 16), r = n >> 16 & 255, g = n >> 8 & 255, b = n & 255;
  if (dark()) {
    return `background:rgba(${r},${g},${b},.18);color:rgb(${
      Math.min(255, r + 80)},${Math.min(255, g + 80)},${Math.min(255, b + 80)});` +
      `border-color:rgba(${r},${g},${b},.4)`;
  }
  const light = 0.299 * r + 0.587 * g + 0.114 * b > 150;
  return `background:#${hex};color:${light ? '#1f2328' : '#fff'}`;
}
// GitHub's status ring: Todo ¼, In progress ½, In review ¾, Done a check.
function statusIcon(status, size = 16) {
  const s = status.toLowerCase(), hex = '#' + statusHex(status);
  const ring = `<circle cx="8" cy="8" r="6.5" fill="none" stroke="${hex}" stroke-width="1.5"` +
    (s === 'draft' ? ' stroke-dasharray="2 2"' : '') + '/>';
  const part = f => {
    const a = 2 * Math.PI * f - Math.PI / 2, x = 8 + 3.6 * Math.cos(a), y = 8 + 3.6 * Math.sin(a);
    return `<path d="M8 8 L8 4.4 A3.6 3.6 0 ${f > .5 ? 1 : 0} 1 ${x} ${y} Z" fill="${hex}"/>`;
  };
  const inner = s === 'todo' ? part(.25) : s === 'in progress' ? part(.5)
    : s === 'in review' ? part(.75)
    : s === 'done' ? `<path d="M5 8 L7.2 10.2 L11.2 5.8" fill="none" stroke="${hex}" stroke-width="1.6" stroke-linecap="round"/>`
    : s === 'draft' ? '' : `<circle cx="8" cy="8" r="1.6" fill="${hex}"/>`;
  return `<svg width="${size}" height="${size}" viewBox="0 0 16 16"><title>${esc(status || 'Open')}</title>${ring}${inner}</svg>`;
}
function relative(iso) {
  const t = new Date(iso), m = (Date.now() - t) / 60000;
  if (m < 1) return 'now';
  if (m < 60) return Math.floor(m) + 'm ago';
  if (m < 1440) return Math.floor(m / 60) + 'h ago';
  if (m < 43200) return Math.floor(m / 1440) + 'd ago';
  const date = t.toLocaleDateString('en-US', {month: 'short', day: 'numeric'});
  return t.getFullYear() === new Date().getFullYear() ? 'on ' + date : `on ${date}, ${t.getFullYear()}`;
}
const avatar = (url, s) => url ? `<img src="${esc(url)}${url.includes('?') ? '&' : '?'}s=${s * 2}" alt="">` : '';
const short = login => login.replace(/^pft-/i, '');

// The page's filters: null = everything.
let hidden = new Set(D.hidden), tags = null, people = D.people ? new Set(D.people) : null;
const collapsed = new Set();
let tab = D.tab === 'issues' ? 'issues' : 'table';
const all = D.repos.flatMap(r => r.issues.map(i => ({...i, repo: r.repository})));

function counted(list, keysOf) {
  const counts = new Map();
  for (const i of list) for (const k of keysOf(i)) counts.set(k, (counts.get(k) || 0) + 1);
  return counts;
}
const byCount = counts => (a, b) => counts.get(b) - counts.get(a) ||
  a.toLowerCase().localeCompare(b.toLowerCase());
function options() {
  const sc = counted(all, i => [i.status]);
  const rank = s => s === '' ? PROJECT.length + 1
    : (PROJECT.indexOf(s.toLowerCase()) + 1 || PROJECT.length + 0.5) - 1;
  const statuses = [...sc.keys()].sort((a, b) => rank(a) - rank(b) || a.localeCompare(b));
  const page = all.filter(i => !hidden.has(i.status));
  const tc = counted(page, i => i.labels.length ? i.labels.map(l => l.name) : ['']);
  const colors = {};
  for (const i of all) for (const l of i.labels) colors[l.name] = l.color;
  const labelNames = [...tc.keys()].filter(k => k).sort(byCount(tc));
  if (tc.has('')) labelNames.push('');
  const pc = counted(page, i => i.assignees.length ? i.assignees.map(a => a.login) : ['']);
  const avatars = {};
  for (const i of all) for (const a of i.assignees) avatars[a.login] = a.avatar;
  const logins = [...pc.keys()].filter(k => k).sort(byCount(pc));
  if (pc.has('')) logins.push('');
  return {
    page,
    status: statuses.map(s => ({value: s, label: s || 'No status', count: sc.get(s),
      hex: statusHex(s), lead: statusIcon(s, 12)})),
    labels: labelNames.map(n => ({value: n, label: n || 'No labels', count: tc.get(n),
      hex: n ? colors[n] : null})),
    people: logins.map(l => ({value: l, label: l ? short(l) : 'Unassigned', title: l || 'Unassigned',
      count: pc.get(l), hex: dark() ? 'ffffff' : '57606a', lead: l ? avatar(avatars[l], 7) : '∅ '})),
  };
}
function shownStatuses(o) {
  const values = o.status.map(x => x.value), shown = values.filter(v => !hidden.has(v));
  return shown.length === values.length ? null : new Set(shown);
}
function labelQuery(set) {
  if (!set) return '';
  const named = [...set].filter(x => x).sort().map(x => JSON.stringify(x)).join(',');
  const none = set.has('');
  return !named ? (none ? 'no:label' : '') : none ? `(label:${named} OR no:label)` : `label:${named}`;
}
// GitHub's search for the page's issues: its statuses and labels, then
// [who] (default: the People row) and any [extra] terms.
function search(extra = [], who = undefined, base = D.base) {
  const q = [base];
  for (const s of [...hidden].sort()) q.push(s === '' ? 'has:status' : `-status:${JSON.stringify(s)}`);
  if (D.single) q.push(labelQuery(tags ?? (D.cardLabels ? new Set(D.cardLabels) : null)));
  if (who !== undefined) q.push(who);
  else if (people) {
    const names = [...new Map([...people].map(p => [p.toLowerCase(), p])).values()]
      .sort((a, b) => a.toLowerCase().localeCompare(b.toLowerCase()));
    q.push(names.length ? '(' + names.map(p => p ? 'assignee:' + p : 'no:assignee').join(' OR ') + ')'
      : 'no:assignee assignee:@me');
  }
  q.push(...extra);
  return D.searchPath + '?q=' + encodeURIComponent(q.filter(x => x).join(' '));
}
const searchUrl = () => search();

// By Label & Assignee: people across (RD, PM, QA, then the rest, busiest
// first), feature labels down (busiest first, No label last), Totals (each
// issue once); every count, person and label a GitHub search.
const TEAMS = ['RD', 'PM', 'QA'];
function tableHtml(shown, base = D.base) {
  const find = (extra = [], who = undefined) => search(extra, who, base);
  const basic = new Set(D.basic);
  const teamOf = login => D.teams[login.toLowerCase()] || '';
  const counts = new Map(), personTotals = new Map(), labelTotals = new Map();
  const avatars = {}, colors = {};
  const bump = (map, key) => map.set(key, (map.get(key) || 0) + 1);
  for (const i of shown) {
    for (const l of i.labels) colors[l.name] = l.color;
    const features = i.labels.map(l => l.name).filter(n => !basic.has(n.toLowerCase()));
    const columns = features.length ? features : [''];
    for (const a of i.assignees) {
      if (people && !people.has(a.login)) continue;
      avatars[a.login] = a.avatar;
      bump(personTotals, a.login);
      const row = counts.get(a.login) ?? new Map();
      for (const c of columns) bump(row, c);
      counts.set(a.login, row);
    }
    for (const c of columns) bump(labelTotals, c);
  }
  if (!counts.size) return '<div class="empty">No assigned issues.</div>';
  const rank = l => { const t = TEAMS.indexOf(teamOf(l)); return t < 0 ? TEAMS.length : t; };
  const logins = [...counts.keys()].sort((a, b) => rank(a) - rank(b) || byCount(personTotals)(a, b));
  const labels = [...labelTotals.keys()].filter(k => k).sort(byCount(labelTotals));
  if (labelTotals.has('')) labels.push('');
  const features = labels.filter(k => k);
  const labelTerm = label => label === ''
    ? features.map(f => '-label:' + JSON.stringify(f)) : ['label:' + JSON.stringify(label)];
  const link = (count, url, cls = '') => count
    ? `<a href="${esc(url)}" target="_blank"${cls ? ` class="${cls}"` : ''}>${count}</a>`
    : '<span class="zero">0</span>';
  const tint = (l, extra = '') => {
    const t = teamOf(l).toLowerCase(), cls = [t, extra].filter(x => x).join(' ');
    return cls ? ` class="${cls}"` : '';
  };
  // Teams side by side: a heading over each one's people, a line between.
  const groups = [];
  for (const l of logins) {
    const team = teamOf(l) || 'Other';
    if (groups.at(-1)?.team === team) groups.at(-1).logins.push(l);
    else groups.push({team, logins: [l]});
  }
  const starts = new Set(groups.map(g => g.logins[0]));
  const edge = l => starts.has(l) ? 'gstart' : '';
  let html = '<div class="matrix"><table><thead><tr><th class="corner" rowspan="2">Label ↓ · Assignee →</th>';
  for (const g of groups) {
    const cls = ['group', g.team === 'Other' ? '' : g.team.toLowerCase(), 'gstart'].filter(x => x).join(' ');
    html += `<th class="${cls}" colspan="${g.logins.length}">${esc(g.team)} <span class="n">${g.logins.length}</span></th>`;
  }
  html += '<th class="total" rowspan="2">Total</th></tr><tr>';
  for (const l of logins) {
    html += `<th${tint(l, edge(l))} title="${esc(l)}"><a class="person" href="${esc(find([], 'assignee:' + l))}" target="_blank">` +
      `${avatar(avatars[l], 12)}<div class="name">${esc(short(l))}</div></a></th>`;
  }
  html += '</tr></thead><tbody>';
  for (const label of labels) {
    html += `<tr><th class="label"><a class="tag" href="${esc(find(labelTerm(label)))}" target="_blank">` +
      `<span class="pill" style="${pillStyle(label ? colors[label] : null)}">${esc(label || 'No label')}</span></a></th>`;
    for (const l of logins) {
      html += `<td${tint(l, edge(l))}>${link(counts.get(l).get(label) || 0, find(labelTerm(label), 'assignee:' + l))}</td>`;
    }
    html += `<td class="total">${link(labelTotals.get(label), find(labelTerm(label)))}</td></tr>`;
  }
  html += '<tr class="total"><th class="label">Total</th>';
  for (const l of logins) html += `<td${tint(l, edge(l))}>${link(personTotals.get(l), find([], 'assignee:' + l))}</td>`;
  html += `<td class="total">${link(shown.length, find())}</td></tr></tbody></table></div>`;
  return html;
}
// A filter row; [groups] (People: RD / PM / QA) add buttons under All ·
// None that pick just that group's pills.
function row(title, key, opts, selected, set, groups = []) {
  const values = opts.map(o => o.value);
  const toggle = v => {
    const next = new Set(selected ?? values);
    next.has(v) ? next.delete(v) : next.add(v);
    set(values.every(x => next.has(x)) ? null : next);
  };
  const div = document.createElement('div');
  div.className = 'row';
  div.innerHTML = `<div class="title">${title}</div><div class="pills"></div>` +
    `<div class="actions"><div><button data-a="all" ${selected ? '' : 'disabled'}>All</button>·<button data-a="none" ${selected && !selected.size ? 'disabled' : ''}>None</button></div>` +
    (groups.length ? '<div class="groups"></div>' : '') + '</div>';
  div.querySelector('[data-a=all]').onclick = () => set(null);
  div.querySelector('[data-a=none]').onclick = () => set(new Set());
  for (const g of groups) {
    const b = document.createElement('button');
    b.type = 'button';
    b.textContent = g.label;
    b.dataset.key = `issue-${key}-group-${g.label}`;
    b.disabled = !g.values.size;
    // On while exactly that group is picked.
    const on = selected && selected.size === g.values.size && [...g.values].every(v => selected.has(v));
    b.className = 'group' + (on ? ' on' : '');
    b.title = g.values.size ? `Only ${g.label}` : `No ${g.label} here`;
    b.onclick = () => set(new Set(g.values));
    div.querySelector('.groups').append(b);
  }
  const pills = div.querySelector('.pills');
  for (const o of opts) {
    const b = document.createElement('button');
    b.type = 'button';
    b.className = 'pill' + (selected && !selected.has(o.value) ? ' off' : '');
    b.dataset.key = `issue-${key}-${o.value}`;
    b.title = (o.title ?? o.label) + ' — click to show or hide';
    b.setAttribute('style', pillStyle(o.hex));
    b.innerHTML = (o.lead ?? '') + (o.compact ? '' : esc(o.label)) + `<span class="c">${o.count}</span>`;
    b.onclick = () => toggle(o.value);
    pills.append(b);
  }
  return div;
}
// A repo heading folds its issues or table away, and back.
function foldable(list) {
  for (const h of list.querySelectorAll('.repo')) h.onclick = () => {
    const r = h.dataset.repo; collapsed.has(r) ? collapsed.delete(r) : collapsed.add(r); render(); };
}
function render() {
  const o = options();
  const statusSel = shownStatuses(o);
  const has = i => (!tags || (i.labels.length ? i.labels.some(l => tags.has(l.name)) : tags.has(''))) &&
    (!people || (i.assignees.length ? i.assignees.some(a => people.has(a.login)) : people.has('')));
  const shown = o.page.filter(has);
  const filtering = statusSel || tags || people;
  document.getElementById('count').textContent = filtering ? `${shown.length} / ${all.length}` : shown.length;
  document.getElementById('search').href = searchUrl();
  // Reset: back to every status, label and person.
  document.getElementById('reset').hidden = !filtering;
  const rows = document.getElementById('rows');
  rows.replaceChildren();
  if (o.status.length) rows.append(row('Status', 'status', o.status, statusSel, s => {
    hidden = s ? new Set(o.status.map(x => x.value).filter(v => !s.has(v))) : new Set(); render(); }));
  if (o.labels.length) rows.append(row('Labels', 'tag', o.labels, tags, s => { tags = s; render(); }));
  // People's RD / PM / QA: just that team's people on these issues.
  const teamPeople = TEAMS.map(t => ({label: t, values: new Set(o.people.map(x => x.value)
    .filter(v => v && (D.teams[v.toLowerCase()] || '') === t))}));
  if (o.people.length) rows.append(row('People', 'person', o.people, people, s => { people = s; render(); }, teamPeople));
  for (const t of document.querySelectorAll('.tab')) t.classList.toggle('on', t.dataset.tab === tab);
  const list = document.getElementById('list');
  if (!shown.length) { list.innerHTML = '<div class="empty">No matching open issues.</div>'; return; }
  if (tab === 'table') {
    let out = '';
    if (D.single) out += tableHtml(shown);
    // Every repo: one table each, under a heading that folds it, like Issues.
    else for (const r of D.repos) {
      const issues = shown.filter(i => i.repo === r.repository);
      if (!issues.length) continue;
      out += `<div class="repo" data-repo="${esc(r.repository)}">${collapsed.has(r.repository) ? '▸' : '▾'} ${esc(r.repository)} <span class="counter">${issues.length}</span></div>`;
      if (!collapsed.has(r.repository)) out += tableHtml(issues, 'is:issue is:open repo:' + r.repository);
    }
    list.innerHTML = out;
    foldable(list);
    return;
  }
  let html = '', n = 0;
  for (const r of D.repos) {
    const issues = shown.filter(i => i.repo === r.repository).sort((a, b) => b.created.localeCompare(a.created));
    if (!issues.length) continue;
    if (!D.single) html += `<div class="repo" data-repo="${esc(r.repository)}">${collapsed.has(r.repository) ? '▸' : '▾'} ${esc(r.repository)} <span class="counter">${issues.length}</span></div>`;
    if (collapsed.has(r.repository)) continue;
    for (const i of issues) {
      // A row number, in the order shown, to point at while talking.
      html += `<a class="issue" href="${esc(i.url)}" target="_blank"><span class="idx">${++n}</span>${statusIcon(i.status)}<div class="body">` +
        `<div class="t">${esc(i.title)}</div><div class="meta">${esc(i.repo)}#${i.number}` +
        (i.author ? ` · ${avatar(i.authorAvatar, 8)} ${esc(i.author)}` : '') + ` opened ${relative(i.created)}</div>` +
        (i.labels.length ? '<div class="labels">' + i.labels.map(l => `<span class="pill" style="${pillStyle(l.color)}">${esc(l.name)}</span>`).join('') + '</div>' : '') +
        (i.assignees.length ? `<div class="meta">Assigned to ${esc(i.assignees.map(a => short(a.login)).join(', '))}</div>` :
          '<div class="meta unassigned">Unassigned</div>') +
        '</div>' + (i.assignees.length ? `<div class="avatars" title="Assigned to ${esc(i.assignees.map(a => a.login).join(', '))}">` +
        i.assignees.slice(0, 3).map(a => avatar(a.avatar, 10)).join('') + '</div>' : '') + '</a>';
    }
  }
  list.innerHTML = html;
  foldable(list);
}
document.title = D.title;
document.getElementById('scope').textContent = D.scope;
document.getElementById('scope').title = D.scopeTitle;
for (const t of document.querySelectorAll('.tab')) t.onclick = () => { tab = t.dataset.tab; render(); };
document.getElementById('reset').onclick = () => {
  hidden = new Set(); tags = null; people = null; render(); };
const themeButton = document.getElementById('theme');
const showTheme = () => themeButton.textContent = dark() ? '☀︎ Light' : '☾ Dark';
themeButton.onclick = () => { root.dataset.theme = dark() ? 'light' : 'dark'; showTheme(); render(); };
showTheme();
render();
''';
