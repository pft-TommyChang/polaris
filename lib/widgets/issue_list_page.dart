import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../github_issues.dart';
import '../issue_monitor.dart';
import 'filter_bar.dart';
import 'github_link.dart';
import 'label_filter_page.dart';
import 'label_pill.dart';
import 'status_style.dart';

class IssueListPage extends StatefulWidget {
  IssueListPage({
    super.key,
    required this.monitor,
    required this.github,
    required IssueWatch watch,
    this.hiddenStatuses = const {},
    this.labelFilters = const {},
    this.assignees,
  }) : watches = [watch];

  /// Every open issue across [watches], grouped under a header per repo.
  const IssueListPage.all({
    super.key,
    required this.monitor,
    required this.github,
    required this.watches,
    this.hiddenStatuses = const {},
    this.labelFilters = const {},
    this.assignees,
  });

  final IssueMonitor monitor;
  final GitHubIssues github;
  final List<IssueWatch> watches;

  /// Statuses hidden where the page was opened from; the Status row starts
  /// here, so the page first shows as many issues as the number tapped.
  final Set<String> hiddenStatuses;

  /// Checked labels per repo key, from each card's label filter.
  final Map<String, Set<String>> labelFilters;

  /// The toolbar's role where the page was opened from (lowercase logins):
  /// the People row starts on that role's people, so the page first shows
  /// as many issues as the card counted. Null = everyone.
  final Set<String>? assignees;

  @override
  State<IssueListPage> createState() => _IssueListPageState();
}

/// Filter panel open / closed, per monitor (one per app run).
final _openFilters = Expando<bool>('filtersOpen');

class _IssueListPageState extends State<IssueListPage> {
  IssueMonitor get monitor => widget.monitor;
  GitHubIssues get github => widget.github;
  List<IssueWatch> get watches => widget.watches;
  Map<String, Set<String>> get labelFilters => widget.labelFilters;

  /// The page's Status row: statuses filtered out (`''` = no status).
  /// Starts as the opener's; only for this visit, nothing is saved.
  late Set<String> hiddenStatuses = {...widget.hiddenStatuses};

  /// The page's Tags row: selected tags (`''` = no labels); `null` = all.
  /// Only for this visit; nothing is saved.
  Set<String>? _tags;

  /// The page's People row: selected assignee logins (`''` = unassigned);
  /// `null` = everyone. Starts on the opener's role, once issues load.
  Set<String>? _people;
  bool _peopleSeeded = false;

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

  /// Statuses on [issues] with counts, in GitHub's project order, then any
  /// others; "No status" last.
  List<FilterOption> _statusOptions(List<GitHubIssue> issues) {
    final counts = <String, int>{};
    for (final issue in issues) {
      counts.update(
        issue.status ?? '',
        (count) => count + 1,
        ifAbsent: () => 1,
      );
    }
    int rank(String status) {
      final index = projectStatuses.indexWhere(
        (name) => name.toLowerCase() == status.toLowerCase(),
      );
      return status.isEmpty
          ? projectStatuses.length + 1
          : index < 0
          ? projectStatuses.length
          : index;
    }

    final dark = Theme.of(context).brightness == Brightness.dark;
    final statuses = counts.keys.toList()
      ..sort((a, b) {
        final byRank = rank(a).compareTo(rank(b));
        return byRank == 0 ? a.compareTo(b) : byRank;
      });
    return [
      for (final status in statuses)
        FilterOption(
          value: status,
          label: status.isEmpty ? 'No status' : status,
          hex: status.statusHex,
          count: counts[status],
          leading: GitHubStatusIcon(
            status: status,
            size: 12,
            color: LabelPill.foregroundFor(status.statusHex, dark: dark),
          ),
        ),
    ];
  }

  /// GitHub search for the page; spans every repo when there are several.
  /// The People row narrows any search to its people.
  Uri get _searchUrl => withAssigneesQuery(_searchUrlForAll, _people);

  Uri get _searchUrlForAll {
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
        // Status row choices: every status on the page's issues.
        final everyStatusIssues = [
          for (final group in groups)
            ...?group.result.snapshot
                ?.withLabels(labelFilters[group.watch.repoKey])
                .issues,
        ];
        // The opener's role, as the People row's first choice: its people
        // on these issues (the card's bars).
        if (!_peopleSeeded && loaded) {
          _peopleSeeded = true;
          if (widget.assignees case final who?) {
            _people = {
              for (final issue in everyStatusIssues)
                for (final login in issue.assignees)
                  if (who.contains(login.toLowerCase())) login,
            };
          }
        }
        final statusOptions = _statusOptions(everyStatusIssues);
        final statusValues = {for (final o in statusOptions) o.value};
        final shownStatuses = statusValues.difference(hiddenStatuses);
        // null = every status, like the other rows.
        final selectedStatuses = shownStatuses.length == statusValues.length
            ? null
            : shownStatuses;
        // Tags / People row choices: from the issues of the shown statuses.
        final pageIssues = [
          for (final issue in everyStatusIssues)
            if (!hiddenStatuses.contains(issue.status ?? '')) issue,
        ];
        final tagOptions = [
          for (final option in tagOptionsFor(pageIssues))
            FilterOption(
              value: option.name,
              label: option.name.isEmpty ? 'No labels' : option.name,
              hex: option.name.isEmpty ? null : option.color,
              count: option.count,
            ),
        ];
        final peopleOptions = assigneeOptions(context, pageIssues);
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
        final palette = GitHubPalette.of(context);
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
                            total:
                                _tags == null &&
                                    _people == null &&
                                    selectedStatuses == null
                                ? null
                                : everyStatusIssues.length,
                            activeFilters: [
                              selectedStatuses,
                              _tags,
                              _people,
                            ].nonNulls.length,
                            filtersOpen: _filtersOpen,
                            onToggleFilters:
                                statusOptions.isEmpty &&
                                    tagOptions.isEmpty &&
                                    peopleOptions.isEmpty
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
                                      if (selectedStatuses case final shown?)
                                        (
                                          'Status',
                                          [
                                            for (final option in statusOptions)
                                              if (shown.contains(option.value))
                                                option.label,
                                          ],
                                        ),
                                      if (_tags case final tags?)
                                        (
                                          'Labels',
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
                                      hiddenStatuses = {};
                                      _tags = null;
                                      _people = null;
                                    }),
                                  )
                                : Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.stretch,
                                    children: [
                                      if (statusOptions.isNotEmpty)
                                        FilterBar(
                                          palette: palette,
                                          icon: Icons.donut_large_outlined,
                                          title: 'Status',
                                          keyName: 'status',
                                          options: statusOptions,
                                          selected: selectedStatuses,
                                          onChanged: (shown) => setState(
                                            () => hiddenStatuses = shown == null
                                                ? {}
                                                : statusValues.difference(
                                                    shown,
                                                  ),
                                          ),
                                        ),
                                      if (tagOptions.isNotEmpty)
                                        FilterBar(
                                          palette: palette,
                                          icon: Icons.sell_outlined,
                                          title: 'Labels',
                                          keyName: 'tag',
                                          options: tagOptions,
                                          selected: _tags,
                                          onChanged: (tags) =>
                                              setState(() => _tags = tags),
                                        ),
                                      if (peopleOptions.isNotEmpty)
                                        FilterBar(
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

  final GitHubPalette palette;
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
  final GitHubPalette palette;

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

  final GitHubPalette palette;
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
/// "Labels: bug, iOS · People: Alice" and Reset. Nothing when no filter is on.
class _FilterSummary extends StatelessWidget {
  const _FilterSummary({
    required this.palette,
    required this.parts,
    required this.onReset,
  });

  final GitHubPalette palette;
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
  final GitHubPalette palette;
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
  final GitHubPalette palette;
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
                  child: GitHubStatusIcon(status: status),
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
                          GitHubAvatar(url: issue.authorAvatar, login: author),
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
                child: GitHubAvatar(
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
