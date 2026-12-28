import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../github_issues.dart';
import '../issue_monitor.dart';
import 'github_link.dart';
import 'label_filter_page.dart';
import 'label_pill.dart';

class IssueListPage extends StatefulWidget {
  IssueListPage({
    super.key,
    required this.monitor,
    required this.github,
    required IssueWatch watch,
    this.hiddenStatuses = const {},
    this.labelFilters = const {},
  }) : watches = [watch];

  /// Every open issue across [watches], grouped under a header per repo.
  const IssueListPage.all({
    super.key,
    required this.monitor,
    required this.github,
    required this.watches,
    this.hiddenStatuses = const {},
    this.labelFilters = const {},
  });

  final IssueMonitor monitor;
  final GitHubIssues github;
  final List<IssueWatch> watches;
  final Set<String> hiddenStatuses;

  /// Checked labels per repo key, from each card's label filter.
  final Map<String, Set<String>> labelFilters;

  @override
  State<IssueListPage> createState() => _IssueListPageState();
}

/// Filter panel open / closed, per monitor (one per app run).
final _openFilters = Expando<bool>('filtersOpen');

class _IssueListPageState extends State<IssueListPage> {
  IssueMonitor get monitor => widget.monitor;
  GitHubIssues get github => widget.github;
  List<IssueWatch> get watches => widget.watches;
  Set<String> get hiddenStatuses => widget.hiddenStatuses;
  Map<String, Set<String>> get labelFilters => widget.labelFilters;

  /// The page's Tags row: selected tags (`''` = no labels); `null` = all.
  /// Only for this visit; nothing is saved.
  Set<String>? _tags;

  /// The page's People row: selected assignee logins (`''` = unassigned);
  /// `null` = everyone.
  Set<String>? _people;

  /// Repos whose issues are folded away on the all-repos page.
  final _collapsedRepos = <String>{};

  /// Whether the Tags / People filters are expanded; remembered for the
  /// app session.
  bool get _filtersOpen => _openFilters[monitor] ?? false;
  set _filtersOpen(bool open) => _openFilters[monitor] = open;

  bool _hasPerson(GitHubIssue issue) {
    final people = _people;
    if (people == null) return true;
    return issue.assignees.isEmpty
        ? people.contains('')
        : issue.assignees.any(people.contains);
  }

  /// Assignees on [issues] with their avatars and counts, most issues
  /// first; "Unassigned" last.
  List<_FilterOption> _peopleOptions(List<GitHubIssue> issues) {
    final counts = <String, int>{};
    final avatars = <String, String>{};
    for (final issue in issues) {
      if (issue.assignees.isEmpty) {
        counts.update('', (count) => count + 1, ifAbsent: () => 1);
      }
      for (final login in issue.assignees) {
        counts.update(login, (count) => count + 1, ifAbsent: () => 1);
      }
      avatars.addAll(issue.assigneeAvatars);
    }
    final logins = counts.keys.where((login) => login.isNotEmpty).toList()
      ..sort((a, b) {
        final byCount = counts[b]!.compareTo(counts[a]!);
        return byCount == 0
            ? a.toLowerCase().compareTo(b.toLowerCase())
            : byCount;
      });
    if (counts.containsKey('')) logins.add('');
    return [
      for (final login in logins)
        _FilterOption(
          value: login,
          label: login.isEmpty ? 'Unassigned' : shortLogin(login),
          count: counts[login],
          leading: login.isEmpty
              ? const Icon(Icons.person_off_outlined, size: 13)
              : _Avatar(url: avatars[login], login: login, size: 14),
          // Avatar and count; the name shows on hover.
          compact: true,
        ),
    ];
  }

  /// GitHub search for the page; spans every repo when there are several.
  Uri get _searchUrl {
    if (watches.length == 1) {
      final watch = watches.single;
      return withLabelQuery(
        watch.urlWithoutStatuses(hiddenStatuses),
        // The Tags row narrows the card's tags further.
        _tags ?? labelFilters[watch.repoKey],
      );
    }
    return Uri.https('github.com', '/issues', {
      'q': [
        'is:issue is:open',
        for (final watch in watches) 'repo:${watch.repository}',
        for (final hidden in hiddenStatuses)
          hidden.isEmpty ? 'has:status' : '-status:${jsonEncode(hidden)}',
      ].join(' '),
    });
  }

  @override
  Widget build(BuildContext context) {
    final watch = watches.first;
    final grouped = watches.length > 1;
    return ListenableBuilder(
      listenable: monitor,
      builder: (context, _) {
        final groups = [
          for (final watch in watches)
            (watch: watch, result: monitor.resultFor(watch)),
        ];
        final loaded = groups.every((group) => group.result.snapshot != null);
        // Tags / People row choices: from every issue the page could show.
        final pageIssues = [
          for (final group in groups)
            ...?group.result.snapshot
                ?.withoutStatuses(hiddenStatuses)
                .withLabels(labelFilters[group.watch.repoKey])
                .issues,
        ];
        final tagOptions = [
          for (final option in tagOptionsFor(pageIssues))
            _FilterOption(
              value: option.name,
              label: option.name.isEmpty ? 'No labels' : option.name,
              hex: option.name.isEmpty ? null : option.color,
              count: option.count,
            ),
        ];
        final peopleOptions = _peopleOptions(pageIssues);
        final sections = [
          for (final group in groups)
            if (group.result.snapshot
                    ?.withoutStatuses(hiddenStatuses)
                    .withLabels(labelFilters[group.watch.repoKey])
                    .withLabels(_tags)
                case final snapshot?)
              if ([
                    for (final issue in snapshot.issues)
                      if (_hasPerson(issue)) issue,
                  ]
                  case final issues when issues.isNotEmpty)
                (
                  repository: group.watch.repository,
                  // Same order as GitHub's default issue list: newest first.
                  issues: issues
                    ..sort((a, b) => b.createdAt.compareTo(a.createdAt)),
                ),
        ];
        final snapshot = loaded ? sections : null;
        final count = sections.fold(
          0,
          (int total, section) => total + section.issues.length,
        );
        final errors = {for (final group in groups) ?group.result.error};
        final error = errors.isEmpty ? null : errors.join(' ');
        final scheme = Theme.of(context).colorScheme;
        final palette = _GitHubPalette.of(context);
        final rows = [
          for (final section in sections) ...[
            if (grouped) (repository: section.repository, issue: null),
            if (!_collapsedRepos.contains(section.repository))
              for (final issue in section.issues)
                (repository: section.repository, issue: issue),
          ],
        ];
        final repoCounts = {
          for (final section in sections)
            section.repository: section.issues.length,
        };
        return Scaffold(
          appBar: AppBar(
            title: Text(switch (watch.assignee) {
              null => 'Open Issues',
              '' => 'New',
              final assignee => assignee,
            }),
            actions: [
              TextButton.icon(
                onPressed: () => openGitHubLink(context, github, _searchUrl),
                icon: const Icon(Icons.open_in_new, size: 16),
                label: const Text('Search on GitHub'),
              ),
              const SizedBox(width: 12),
            ],
          ),
          body: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (error != null)
                Container(
                  color: scheme.errorContainer,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 7,
                  ),
                  child: Text(
                    snapshot == null ? error : '$error Showing last results.',
                    style: TextStyle(color: scheme.onErrorContainer),
                  ),
                ),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(12, 4, 12, 12),
                  // GitHub's bordered issue box: header row + issue rows.
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      border: Border.all(color: palette.border),
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(6),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          _BoxHeader(
                            palette: palette,
                            count: snapshot == null ? null : count,
                            // "5 / 23" while the filters hide some issues.
                            total: _tags == null && _people == null
                                ? null
                                : pageIssues.length,
                            activeFilters: [_tags, _people].nonNulls.length,
                            filtersOpen: _filtersOpen,
                            onToggleFilters:
                                tagOptions.isEmpty && peopleOptions.isEmpty
                                ? null
                                : () => setState(
                                    () => _filtersOpen = !_filtersOpen,
                                  ),
                            scope: grouped
                                ? plural(watches.length, 'repo')
                                : watch.repoName,
                            scopeTooltip: watches
                                .map((watch) => watch.repository)
                                .join('\n'),
                            refreshing: monitor.refreshing,
                            onRefresh: monitor.refresh,
                          ),
                          // Collapsible filters; when collapsed but active, a
                          // one-line summary keeps the filtering visible.
                          AnimatedSize(
                            duration: const Duration(milliseconds: 180),
                            curve: Curves.easeInOut,
                            alignment: Alignment.topCenter,
                            child: !_filtersOpen
                                ? _FilterSummary(
                                    palette: palette,
                                    parts: [
                                      if (_tags case final tags?)
                                        (
                                          'Tags',
                                          [
                                            for (final option in tagOptions)
                                              if (tags.contains(option.value))
                                                option.label,
                                          ],
                                        ),
                                      if (_people case final people?)
                                        (
                                          'People',
                                          [
                                            for (final option in peopleOptions)
                                              if (people.contains(option.value))
                                                option.label,
                                          ],
                                        ),
                                    ],
                                    onReset: () => setState(() {
                                      _tags = null;
                                      _people = null;
                                    }),
                                  )
                                : Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.stretch,
                                    children: [
                                      if (tagOptions.isNotEmpty)
                                        _FilterBar(
                                          palette: palette,
                                          icon: Icons.sell_outlined,
                                          title: 'Tags',
                                          keyName: 'tag',
                                          options: tagOptions,
                                          selected: _tags,
                                          onChanged: (tags) =>
                                              setState(() => _tags = tags),
                                        ),
                                      if (peopleOptions.isNotEmpty)
                                        _FilterBar(
                                          palette: palette,
                                          icon: Icons.person_outline,
                                          title: 'People',
                                          keyName: 'person',
                                          options: peopleOptions,
                                          selected: _people,
                                          onChanged: (people) =>
                                              setState(() => _people = people),
                                        ),
                                    ],
                                  ),
                          ),
                          if (snapshot == null)
                            Expanded(
                              child: Center(
                                child: Text(
                                  error == null
                                      ? 'Loading issues…'
                                      : 'Unable to load these issues.',
                                  style: TextStyle(color: palette.muted),
                                ),
                              ),
                            )
                          else if (rows.isEmpty)
                            Expanded(
                              child: Center(
                                child: Text(
                                  'No matching open issues.',
                                  style: TextStyle(color: palette.muted),
                                ),
                              ),
                            )
                          else
                            Expanded(
                              child: ListView.builder(
                                itemCount: rows.length,
                                itemBuilder: (context, index) {
                                  final (:repository, :issue) = rows[index];
                                  return DecoratedBox(
                                    decoration: BoxDecoration(
                                      border: Border(
                                        top: BorderSide(color: palette.border),
                                      ),
                                    ),
                                    child: issue == null
                                        ? _RepoHeader(
                                            repository: repository,
                                            palette: palette,
                                            count: repoCounts[repository] ?? 0,
                                            collapsed: _collapsedRepos.contains(
                                              repository,
                                            ),
                                            onToggle: () => setState(() {
                                              if (!_collapsedRepos.remove(
                                                repository,
                                              )) {
                                                _collapsedRepos.add(repository);
                                              }
                                            }),
                                          )
                                        : _IssueRow(
                                            repository: repository,
                                            issue: issue,
                                            palette: palette,
                                            onOpen: () => openGitHubLink(
                                              context,
                                              github,
                                              issue.urlFor(repository),
                                            ),
                                          ),
                                  );
                                },
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

/// Colors from GitHub's issue list (Primer light / dark).
class _GitHubPalette {
  const _GitHubPalette({
    required this.dark,
    required this.border,
    required this.headerBackground,
    required this.hover,
    required this.text,
    required this.muted,
    required this.open,
    required this.done,
    required this.link,
  });

  factory _GitHubPalette.of(BuildContext context) =>
      Theme.of(context).brightness == Brightness.dark
      ? const _GitHubPalette(
          dark: true,
          border: Color(0xff3d444d),
          headerBackground: Color(0x0dffffff),
          hover: Color(0x0affffff),
          text: Color(0xfff0f6fc),
          muted: Color(0xff9198a1),
          open: Color(0xff3fb950),
          done: Color(0xffab7df8),
          link: Color(0xff4493f8),
        )
      : const _GitHubPalette(
          dark: false,
          border: Color(0xffd1d9e0),
          headerBackground: Color(0xfff6f8fa),
          hover: Color(0xfff6f8fa),
          text: Color(0xff1f2328),
          muted: Color(0xff59636e),
          open: Color(0xff1a7f37),
          done: Color(0xff8250df),
          link: Color(0xff0969da),
        );

  final bool dark;
  final Color border;
  final Color headerBackground;
  final Color hover;
  final Color text;
  final Color muted;
  final Color open;

  /// Closed-as-done purple, as on GitHub.
  final Color done;
  final Color link;
}

/// One choice on a filter row: a tag or a person.
class _FilterOption {
  const _FilterOption({
    required this.value,
    required this.label,
    this.hex,
    this.count,
    this.leading,
    this.compact = false,
  });

  /// Tag name or login; `''` = no labels / unassigned.
  final String value;
  final String label;

  /// Just [leading] and the count, with [label] as a hover tooltip.
  final bool compact;
  final String? hex;
  final int? count;
  final Widget? leading;
}

/// A filter row under the box header (Tags, People): tap a pill to select
/// or unselect it; All / Clear under the title. [selected] `null` means
/// everything.
class _FilterBar extends StatelessWidget {
  const _FilterBar({
    required this.palette,
    required this.icon,
    required this.title,
    required this.keyName,
    required this.options,
    required this.selected,
    required this.onChanged,
  });

  final _GitHubPalette palette;
  final IconData icon;
  final String title;

  /// Keys: issue-{keyName}-{value}, issue-{keyName}s, …s-all, …s-clear.
  final String keyName;
  final List<_FilterOption> options;
  final Set<String>? selected;
  final ValueChanged<Set<String>?> onChanged;

  void _toggle(String tag) {
    final all = {for (final option in options) option.value};
    final next = {...selected ?? all};
    if (!next.remove(tag)) next.add(tag);
    onChanged(all.every(next.contains) ? null : next);
  }

  @override
  Widget build(BuildContext context) {
    final selected = this.selected;
    // Small text links under the title: All / None.
    Widget action(String key, String text, String tip, VoidCallback? onTap) =>
        Tooltip(
          message: tip,
          child: InkWell(
            key: ValueKey(key),
            onTap: onTap,
            borderRadius: BorderRadius.circular(4),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 3, vertical: 1),
              child: Text(
                text,
                style: TextStyle(
                  fontSize: 11,
                  color: onTap == null
                      ? palette.muted.withValues(alpha: 0.4)
                      : palette.link,
                ),
              ),
            ),
          ),
        );
    return Container(
      decoration: BoxDecoration(
        color: palette.headerBackground,
        border: Border(top: BorderSide(color: palette.border)),
      ),
      padding: const EdgeInsets.fromLTRB(14, 5, 10, 5),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Title with All / Clear below it; the pills get the full width.
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                height: 23,
                child: Row(
                  children: [
                    Icon(icon, size: 14, color: palette.muted),
                    const SizedBox(width: 6),
                    Text(
                      title,
                      style: TextStyle(
                        color: palette.muted,
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
              Row(
                children: [
                  action(
                    'issue-${keyName}s-all',
                    'All',
                    'Select all ${title.toLowerCase()}',
                    selected == null ? null : () => onChanged(null),
                  ),
                  Text('·', style: TextStyle(color: palette.muted)),
                  action(
                    'issue-${keyName}s-clear',
                    'None',
                    'Unselect all ${title.toLowerCase()}',
                    selected?.isEmpty == true ? null : () => onChanged({}),
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(width: 10),
          Expanded(
            // Wraps onto more lines when the tags don't fit.
            child: Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Wrap(
                key: ValueKey('issue-${keyName}s'),
                spacing: 4,
                runSpacing: 4,
                children: [
                  for (final option in options)
                    GestureDetector(
                      key: ValueKey('issue-$keyName-${option.value}'),
                      onTap: () => _toggle(option.value),
                      child: MouseRegion(
                        cursor: SystemMouseCursors.click,
                        child: Opacity(
                          opacity:
                              selected == null ||
                                  selected.contains(option.value)
                              ? 1
                              : 0.35,
                          child: Tooltip(
                            message: option.compact ? option.label : '',
                            child: LabelPill(
                              name: option.label,
                              hex: option.hex,
                              dark: palette.dark,
                              fontSize: 11,
                              count: option.count,
                              leading: option.leading,
                              showName: !option.compact,
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _BoxHeader extends StatelessWidget {
  const _BoxHeader({
    required this.palette,
    required this.count,
    required this.scope,
    required this.scopeTooltip,
    required this.refreshing,
    required this.onRefresh,
    this.total,
    this.activeFilters = 0,
    this.filtersOpen = false,
    this.onToggleFilters,
  });

  final _GitHubPalette palette;
  final int? count;

  /// Before filtering; shown as "count / total" while filters are on.
  final int? total;
  final int activeFilters;
  final bool filtersOpen;
  final VoidCallback? onToggleFilters;
  final String scope;
  final String scopeTooltip;
  final bool refreshing;
  final VoidCallback onRefresh;

  @override
  Widget build(BuildContext context) {
    return Container(
      color: palette.headerBackground,
      padding: const EdgeInsets.fromLTRB(14, 9, 14, 9),
      child: LayoutBuilder(
        builder: (context, constraints) {
          // Leave room for the reload button.
          final maxLeft = math.max(0.0, constraints.maxWidth - 40);
          return Row(
            children: [
              // Open, its count and Filter at their natural width (scaling down
              // only if the window is too narrow); repo and reload stay right.
              ConstrainedBox(
                constraints: BoxConstraints(maxWidth: maxLeft),
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.adjust, size: 16, color: palette.text),
                      const SizedBox(width: 6),
                      Text(
                        'Open',
                        style: TextStyle(
                          color: palette.text,
                          fontWeight: FontWeight.w600,
                          fontSize: 14,
                        ),
                      ),
                      if (count != null) ...[
                        const SizedBox(width: 6),
                        _CounterPill(
                          key: const ValueKey('open-count'),
                          count: count!,
                          total: total,
                          palette: palette,
                        ),
                      ],
                      if (onToggleFilters case final toggle?) ...[
                        const SizedBox(width: 8),
                        _FilterToggle(
                          palette: palette,
                          active: activeFilters,
                          open: filtersOpen,
                          onTap: toggle,
                          showLabel: MediaQuery.sizeOf(context).width >= 380,
                        ),
                      ],
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Tooltip(
                  message: scopeTooltip,
                  child: Text(
                    scope,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.end,
                    style: TextStyle(color: palette.muted, fontSize: 13),
                  ),
                ),
              ),
              const SizedBox(width: 4),
              // Reload; a small spinner while refreshing.
              SizedBox.square(
                dimension: 24,
                child: refreshing
                    ? const Center(
                        child: SizedBox.square(
                          dimension: 13,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        ),
                      )
                    : IconButton(
                        key: const ValueKey('issue-list-refresh'),
                        tooltip: 'Refresh',
                        onPressed: onRefresh,
                        padding: EdgeInsets.zero,
                        iconSize: 16,
                        color: palette.muted,
                        icon: const Icon(Icons.refresh),
                      ),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _CounterPill extends StatelessWidget {
  const _CounterPill({
    super.key,
    required this.count,
    required this.palette,
    this.total,
  });

  final int count;
  final int? total;
  final _GitHubPalette palette;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 1),
    decoration: BoxDecoration(
      color: palette.dark ? const Color(0x33656c76) : const Color(0x26818b98),
      borderRadius: BorderRadius.circular(10),
    ),
    child: Text(
      total == null ? '$count' : '$count / $total',
      style: TextStyle(
        color: palette.text,
        fontSize: 12,
        fontWeight: FontWeight.w500,
      ),
    ),
  );
}

/// Header button that opens / closes the filters; shows how many filters
/// are on.
class _FilterToggle extends StatelessWidget {
  const _FilterToggle({
    required this.palette,
    required this.active,
    required this.open,
    required this.onTap,
    this.showLabel = true,
  });

  final _GitHubPalette palette;
  final int active;
  final bool open;
  final VoidCallback onTap;

  /// "Filter" next to the icon; dropped in narrow windows.
  final bool showLabel;

  @override
  Widget build(BuildContext context) {
    final color = active > 0 ? palette.link : palette.muted;
    return InkWell(
      key: const ValueKey('issue-filters-toggle'),
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(6, 2, 2, 2),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              active > 0 ? Icons.filter_alt : Icons.filter_alt_outlined,
              size: 14,
              color: color,
            ),
            if (showLabel) ...[
              const SizedBox(width: 3),
              Text('Filter', style: TextStyle(color: color, fontSize: 12)),
            ],
            if (active > 0) ...[
              const SizedBox(width: 4),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 5),
                decoration: BoxDecoration(
                  color: palette.link.withValues(alpha: 0.2),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  '$active',
                  style: TextStyle(color: palette.link, fontSize: 10),
                ),
              ),
            ],
            Icon(
              open ? Icons.arrow_drop_up : Icons.arrow_drop_down,
              size: 18,
              color: color,
            ),
          ],
        ),
      ),
    );
  }
}

/// One line under the header while the filters are collapsed but on:
/// "Tags: bug, iOS · People: Alice" and Reset. Nothing when no filter is on.
class _FilterSummary extends StatelessWidget {
  const _FilterSummary({
    required this.palette,
    required this.parts,
    required this.onReset,
  });

  final _GitHubPalette palette;
  final List<(String, List<String>)> parts;
  final VoidCallback onReset;

  @override
  Widget build(BuildContext context) {
    if (parts.isEmpty) return const SizedBox(width: double.infinity);
    final summary = [
      for (final (title, names) in parts)
        '$title: ${names.isEmpty ? 'none' : names.join(', ')}',
    ].join('  ·  ');
    return Container(
      key: const ValueKey('issue-filters-summary'),
      decoration: BoxDecoration(
        color: palette.headerBackground,
        border: Border(top: BorderSide(color: palette.border)),
      ),
      padding: const EdgeInsets.fromLTRB(14, 4, 8, 4),
      child: Row(
        children: [
          Icon(Icons.filter_alt, size: 13, color: palette.link),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              summary,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(color: palette.muted, fontSize: 12),
            ),
          ),
          TextButton(
            key: const ValueKey('issue-filters-reset'),
            style: const ButtonStyle(
              visualDensity: VisualDensity.compact,
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              padding: WidgetStatePropertyAll(
                EdgeInsets.symmetric(horizontal: 6),
              ),
              minimumSize: WidgetStatePropertyAll(Size(0, 22)),
            ),
            onPressed: onReset,
            child: const Text('Reset', style: TextStyle(fontSize: 12)),
          ),
        ],
      ),
    );
  }
}

/// A repo's heading on the all-repos page; tap to fold its issues away.
class _RepoHeader extends StatelessWidget {
  const _RepoHeader({
    required this.repository,
    required this.palette,
    required this.count,
    required this.collapsed,
    required this.onToggle,
  });

  final String repository;
  final _GitHubPalette palette;
  final int count;
  final bool collapsed;
  final VoidCallback onToggle;

  @override
  Widget build(BuildContext context) => Material(
    color: palette.headerBackground,
    child: InkWell(
      key: ValueKey('repo-header-$repository'),
      onTap: onToggle,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(8, 7, 14, 7),
        child: Row(
          children: [
            Icon(
              collapsed ? Icons.arrow_right : Icons.arrow_drop_down,
              size: 18,
              color: palette.muted,
            ),
            const SizedBox(width: 2),
            Icon(Icons.book_outlined, size: 14, color: palette.muted),
            const SizedBox(width: 6),
            Flexible(
              child: Text(
                repository,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: palette.text,
                  fontWeight: FontWeight.w600,
                  fontSize: 13,
                ),
              ),
            ),
            const SizedBox(width: 6),
            _CounterPill(count: count, palette: palette),
          ],
        ),
      ),
    ),
  );
}

class _IssueRow extends StatefulWidget {
  const _IssueRow({
    required this.repository,
    required this.issue,
    required this.palette,
    required this.onOpen,
  });

  final String repository;
  final GitHubIssue issue;
  final _GitHubPalette palette;
  final VoidCallback onOpen;

  @override
  State<_IssueRow> createState() => _IssueRowState();
}

class _IssueRowState extends State<_IssueRow> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final issue = widget.issue;
    final palette = widget.palette;
    final muted = TextStyle(color: palette.muted, fontSize: 12);
    final status = issue.status;

    return Material(
      color: _hovered ? palette.hover : Colors.transparent,
      child: InkWell(
        onTap: widget.onOpen,
        onHover: (hovered) => setState(() => _hovered = hovered),
        hoverColor: Colors.transparent,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.only(top: 2),
                // Like GitHub: the status is the leading icon, not a tag.
                child: Tooltip(
                  // GitHub's own status name ("In review", not "Review").
                  message: status ?? 'Open',
                  child: _StatusIcon(status: status, palette: palette),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      issue.title,
                      style: TextStyle(
                        color: _hovered ? palette.link : palette.text,
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                        height: 1.35,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Wrap(
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(
                          '${widget.repository}#${issue.number}'
                          '${issue.author == null ? '' : ' · '}',
                          style: muted,
                        ),
                        if (issue.author case final author?) ...[
                          _Avatar(url: issue.authorAvatar, login: author),
                          const SizedBox(width: 4),
                          Text(author, style: muted),
                        ],
                        Text(
                          ' opened ${_relative(issue.createdAt)}',
                          style: muted,
                        ),
                      ],
                    ),
                    if (issue.labels.isNotEmpty) ...[
                      const SizedBox(height: 6),
                      Wrap(
                        spacing: 4,
                        runSpacing: 4,
                        children: [
                          for (final label in issue.labels)
                            LabelPill(
                              name: label,
                              hex: issue.labelColors[label],
                              dark: palette.dark,
                            ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
              if (issue.assignees.isNotEmpty) ...[
                const SizedBox(width: 10),
                Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: Tooltip(
                    message: 'Assigned to ${issue.assignees.join(', ')}',
                    child: _AvatarStack(issue: issue),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// "3d ago", like GitHub's relative timestamps.
String _relative(DateTime time) {
  final elapsed = DateTime.now().difference(time);
  if (elapsed.inMinutes < 1) return 'now';
  if (elapsed.inHours < 1) return '${elapsed.inMinutes}m ago';
  if (elapsed.inDays < 1) return '${elapsed.inHours}h ago';
  if (elapsed.inDays < 30) return '${elapsed.inDays}d ago';
  const months = [
    'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', //
    'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
  ];
  final date = '${months[time.month - 1]} ${time.day}';
  return time.year == DateTime.now().year
      ? 'on $date'
      : 'on $date, ${time.year}';
}

class _Avatar extends StatelessWidget {
  const _Avatar({required this.url, required this.login, this.size = 16});

  final String? url;
  final String login;
  final double size;

  @override
  Widget build(BuildContext context) {
    final fallback = Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      color: Colors.blueGrey,
      child: Text(
        login.isEmpty ? '?' : login[0].toUpperCase(),
        style: TextStyle(color: Colors.white, fontSize: size * 0.55),
      ),
    );
    final source = url;
    return ClipOval(
      child: source == null
          ? fallback
          : Image.network(
              Uri.parse(source)
                  .replace(
                    queryParameters: {
                      ...Uri.parse(source).queryParameters,
                      's': '${(size * 3).round()}',
                    },
                  )
                  .toString(),
              width: size,
              height: size,
              fit: BoxFit.cover,
              errorBuilder: (_, _, _) => fallback,
            ),
    );
  }
}

class _AvatarStack extends StatelessWidget {
  const _AvatarStack({required this.issue});

  final GitHubIssue issue;

  @override
  Widget build(BuildContext context) {
    const size = 20.0;
    const overlap = 8.0;
    final shown = issue.assignees.take(3).toList();
    final ring = Theme.of(context).scaffoldBackgroundColor;
    return SizedBox(
      width: size + (shown.length - 1) * (size - overlap),
      height: size,
      child: Stack(
        children: [
          for (final (index, login) in shown.indexed)
            Positioned(
              left: index * (size - overlap),
              child: Container(
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(color: ring, width: 1.5),
                ),
                child: _Avatar(
                  url: issue.assigneeAvatars[login],
                  login: login,
                  size: size - 3,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// An issue's project status drawn the way GitHub's issue list does: a
/// ring that fills as work progresses (Draft dashed, Backlog dotted, Todo ¼,
/// In progress ½, In review ¾, Done a purple check). No status, or one
/// GitHub doesn't ship, shows the plain open-issue icon.
class _StatusIcon extends StatelessWidget {
  const _StatusIcon({required this.status, required this.palette});

  final String? status;
  final _GitHubPalette palette;

  @override
  Widget build(BuildContext context) {
    final kind = switch (status?.toLowerCase()) {
      'draft' => _StatusKind.draft,
      'todo' => _StatusKind.todo,
      'in progress' => _StatusKind.inProgress,
      'in review' => _StatusKind.inReview,
      'done' => _StatusKind.done,
      _ => _StatusKind.open, // Backlog, none, or a custom status
    };
    final color = switch (kind) {
      _StatusKind.draft => palette.muted,
      _StatusKind.done => palette.done,
      _ => palette.open,
    };
    return SizedBox.square(
      key: ValueKey('status-icon-${kind.name}'),
      dimension: 16,
      child: CustomPaint(painter: _StatusPainter(kind, color)),
    );
  }
}

enum _StatusKind { open, draft, todo, inProgress, inReview, done }

class _StatusPainter extends CustomPainter {
  const _StatusPainter(this.kind, this.color);

  final _StatusKind kind;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final ring = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5;
    final fill = Paint()..color = color;
    const radius = 6.5;

    if (kind == _StatusKind.draft) {
      // Dashed ring: 12 short arcs.
      const dashes = 12;
      const sweep = 2 * math.pi / dashes;
      for (var i = 0; i < dashes; i++) {
        canvas.drawArc(
          Rect.fromCircle(center: center, radius: radius),
          i * sweep,
          sweep * 0.55,
          false,
          ring,
        );
      }
      return;
    }
    canvas.drawCircle(center, radius, ring);
    switch (kind) {
      case _StatusKind.open:
        canvas.drawCircle(center, 1.6, fill);
      case _StatusKind.todo || _StatusKind.inProgress || _StatusKind.inReview:
        final fraction = switch (kind) {
          _StatusKind.todo => 0.25,
          _StatusKind.inProgress => 0.5,
          _ => 0.75,
        };
        canvas.drawArc(
          Rect.fromCircle(center: center, radius: 3.6),
          -math.pi / 2,
          2 * math.pi * fraction,
          true,
          fill,
        );
      case _StatusKind.done:
        final check = Path()
          ..moveTo(center.dx - 3, center.dy)
          ..lineTo(center.dx - 0.8, center.dy + 2.2)
          ..lineTo(center.dx + 3.2, center.dy - 2.2);
        canvas.drawPath(
          check,
          Paint()
            ..color = color
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.6
            ..strokeCap = StrokeCap.round
            ..strokeJoin = StrokeJoin.round,
        );
      case _StatusKind.draft:
        break;
    }
  }

  @override
  bool shouldRepaint(_StatusPainter old) =>
      old.kind != kind || old.color != color;
}
