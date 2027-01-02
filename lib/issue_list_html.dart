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

/// The Open Issues list as a local HTML page for the browser, filtered
/// there: Status, Labels and People rows, always shown (tap a pill to
/// toggle it; All / None at the right), Reset and "n / total" while filtered,
/// and Search on GitHub for the same issues. Starts with [hiddenStatuses]
/// off and, with [people] (the toolbar role's logins on these issues),
/// only them; light or [dark] at first, a button switches. A snapshot:
/// opening it again from Polaris shows the latest.
String issueListHtml({
  required String title,
  required List<IssueListSection> sections,
  Set<String> hiddenStatuses = const {},
  Set<String>? people,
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
<h1>${escape(title)}</h1>
<div class="box">
  <div class="head">
    <span class="open">◉ Open</span><span class="counter" id="count"></span>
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
  --line:#d1d9e0; --head:#f6f8fa; --link:#0969da; --hover:#f6f8fa; }
:root[data-theme=dark] { color-scheme: dark; --bg:#0d1117; --fg:#f0f6fc;
  --muted:#9198a1; --line:#3d444d; --head:#151b23; --link:#4493f8;
  --hover:#151b23; }
* { box-sizing: border-box; }
body { margin: 0; padding: 16px; background: var(--bg); color: var(--fg);
  font: 14px -apple-system, BlinkMacSystemFont, "Segoe UI", sans-serif; }
h1 { font-size: 18px; font-weight: 600; margin: 0 auto 12px; max-width: 1200px; }
.box { border: 1px solid var(--line); border-radius: 6px; overflow: hidden;
  max-width: 1200px; margin: 0 auto; }
.head { display: flex; align-items: center; gap: 8px; padding: 10px 14px;
  background: var(--head); position: sticky; top: 0; z-index: 1; }
.open { font-weight: 600; }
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
.row { display: flex; gap: 10px; padding: 6px 10px 6px 14px;
  background: var(--head); border-top: 1px solid var(--line); }
.row .title { min-width: 64px; line-height: 23px; color: var(--muted);
  font-size: 12px; font-weight: 600; }
.pills { flex: 1; display: flex; flex-wrap: wrap; gap: 4px; padding-top: 2px; }
.row .actions { white-space: nowrap; line-height: 23px; color: var(--muted);
  font-size: 11px; }
.row .actions button { background: none; border: none; padding: 0 3px;
  color: var(--link); font-size: 11px; }
.row .actions button:disabled { color: var(--muted); opacity: .4; cursor: default; }
#reset { color: var(--link); }
#reset[hidden] { display: none; }
.pill { display: inline-flex; align-items: center; gap: 4px; height: 20px;
  padding: 0 7px; border-radius: 10px; font-size: 11px; font-weight: 500;
  border: 1px solid transparent; white-space: nowrap; }
button.pill.off { filter: grayscale(1); opacity: .4; }
.pill .c { opacity: .8; font-size: 10px; }
.pill img { width: 14px; height: 14px; border-radius: 50%; }
.repo { display: flex; align-items: center; gap: 6px; padding: 7px 14px 7px 8px;
  background: var(--head); border-top: 1px solid var(--line); cursor: pointer;
  font-weight: 600; font-size: 13px; }
.issue { display: flex; gap: 8px; padding: 10px 14px;
  border-top: 1px solid var(--line); color: inherit; text-decoration: none; }
.issue:hover { background: var(--hover); }
.issue:hover .t { color: var(--link); }
.issue svg { flex: none; margin-top: 3px; }
.issue .body { flex: 1; min-width: 0; }
.issue .t { font-size: 15px; font-weight: 600; line-height: 1.35; }
.issue .meta { color: var(--muted); font-size: 12px; margin-top: 3px;
  display: flex; align-items: center; gap: 4px; flex-wrap: wrap; }
.issue .meta img { width: 16px; height: 16px; border-radius: 50%; }
.issue .labels { display: flex; flex-wrap: wrap; gap: 4px; margin-top: 6px; }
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
      count: pc.get(l), hex: dark() ? 'ffffff' : '57606a', lead: l ? avatar(avatars[l], 7) : '∅',
      compact: true})),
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
function searchUrl() {
  const q = [D.base];
  for (const s of [...hidden].sort()) q.push(s === '' ? 'has:status' : `-status:${JSON.stringify(s)}`);
  if (D.single) q.push(labelQuery(tags ?? (D.cardLabels ? new Set(D.cardLabels) : null)));
  if (people) {
    const names = [...new Map([...people].map(p => [p.toLowerCase(), p])).values()]
      .sort((a, b) => a.toLowerCase().localeCompare(b.toLowerCase()));
    q.push(names.length ? '(' + names.map(p => p ? 'assignee:' + p : 'no:assignee').join(' OR ') + ')'
      : 'no:assignee assignee:@me');
  }
  return D.searchPath + '?q=' + encodeURIComponent(q.filter(x => x).join(' '));
}
function row(title, key, opts, selected, set) {
  const values = opts.map(o => o.value);
  const toggle = v => {
    const next = new Set(selected ?? values);
    next.has(v) ? next.delete(v) : next.add(v);
    set(values.every(x => next.has(x)) ? null : next);
  };
  const div = document.createElement('div');
  div.className = 'row';
  div.innerHTML = `<div class="title">${title}</div><div class="pills"></div>` +
    `<div class="actions"><button data-a="all" ${selected ? '' : 'disabled'}>All</button>·<button data-a="none" ${selected && !selected.size ? 'disabled' : ''}>None</button></div>`;
  div.querySelector('[data-a=all]').onclick = () => set(null);
  div.querySelector('[data-a=none]').onclick = () => set(new Set());
  const pills = div.querySelector('.pills');
  for (const o of opts) {
    const b = document.createElement('button');
    b.type = 'button';
    b.className = 'pill' + (selected && !selected.has(o.value) ? ' off' : '');
    b.dataset.key = `issue-${key}-${o.value}`;
    b.title = o.title ?? '';
    b.setAttribute('style', pillStyle(o.hex));
    b.innerHTML = (o.lead ?? '') + (o.compact ? '' : esc(o.label)) + `<span class="c">${o.count}</span>`;
    b.onclick = () => toggle(o.value);
    pills.append(b);
  }
  return div;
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
  if (o.people.length) rows.append(row('People', 'person', o.people, people, s => { people = s; render(); }));
  const list = document.getElementById('list');
  if (!shown.length) { list.innerHTML = '<div class="empty">No matching open issues.</div>'; return; }
  let html = '';
  for (const r of D.repos) {
    const issues = shown.filter(i => i.repo === r.repository).sort((a, b) => b.created.localeCompare(a.created));
    if (!issues.length) continue;
    if (!D.single) html += `<div class="repo" data-repo="${esc(r.repository)}">${collapsed.has(r.repository) ? '▸' : '▾'} ${esc(r.repository)} <span class="counter">${issues.length}</span></div>`;
    if (collapsed.has(r.repository)) continue;
    for (const i of issues) {
      html += `<a class="issue" href="${esc(i.url)}" target="_blank">${statusIcon(i.status)}<div class="body">` +
        `<div class="t">${esc(i.title)}</div><div class="meta">${esc(i.repo)}#${i.number}` +
        (i.author ? ` · ${avatar(i.authorAvatar, 8)} ${esc(i.author)}` : '') + ` opened ${relative(i.created)}</div>` +
        (i.labels.length ? '<div class="labels">' + i.labels.map(l => `<span class="pill" style="${pillStyle(l.color)}">${esc(l.name)}</span>`).join('') + '</div>' : '') +
        '</div>' + (i.assignees.length ? `<div class="avatars" title="Assigned to ${esc(i.assignees.map(a => a.login).join(', '))}">` +
        i.assignees.slice(0, 3).map(a => avatar(a.avatar, 10)).join('') + '</div>' : '') + '</a>';
    }
  }
  list.innerHTML = html;
  for (const h of list.querySelectorAll('.repo')) h.onclick = () => {
    const r = h.dataset.repo; collapsed.has(r) ? collapsed.delete(r) : collapsed.add(r); render(); };
}
document.title = D.title;
document.getElementById('scope').textContent = D.scope;
document.getElementById('scope').title = D.scopeTitle;
document.getElementById('reset').onclick = () => {
  hidden = new Set(); tags = null; people = null; render(); };
const themeButton = document.getElementById('theme');
const showTheme = () => themeButton.textContent = dark() ? '☀︎ Light' : '☾ Dark';
themeButton.onclick = () => { root.dataset.theme = dark() ? 'light' : 'dark'; showTheme(); render(); };
showTheme();
render();
''';
