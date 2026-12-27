import 'dart:convert';

import 'package:flutter/material.dart';

import '../github_issues.dart';
import '../issue_monitor.dart';
import 'github_link.dart';
import 'label_pill.dart';
import 'status_style.dart';

class IssueListPage extends StatelessWidget {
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

  /// GitHub search for the page; spans every repo when there are several.
  Uri get _searchUrl {
    if (watches.length == 1) {
      final watch = watches.single;
      return withLabelQuery(
        watch.urlWithoutStatuses(hiddenStatuses),
        labelFilters[watch.repoKey],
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
        final sections = [
          for (final group in groups)
            if (group.result.snapshot
                    ?.withoutStatuses(hiddenStatuses)
                    .withLabels(labelFilters[group.watch.repoKey])
                case final snapshot? when snapshot.issues.isNotEmpty)
              (
                repository: group.watch.repository,
                // Same order as GitHub's default issue list: newest first.
                issues: [...snapshot.issues]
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
            for (final issue in section.issues)
              (repository: section.repository, issue: issue),
          ],
        ];
        final labelFiltered = watches.any(
          (watch) => labelFilters.containsKey(watch.repoKey),
        );
        final statusLabel = watch.status == null && hiddenStatuses.isNotEmpty
            ? 'Filtered statuses'
            : watch.status == null
            ? null
            : watch.statusLabel;
        final filterLabel = [
          ?statusLabel,
          if (labelFiltered) 'Filtered labels',
        ].join(' · ');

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
                            filterLabel: filterLabel.isEmpty
                                ? null
                                : filterLabel,
                            filterStatus: watch.status,
                            scope: grouped
                                ? plural(watches.length, 'repo')
                                : watch.repoName,
                            scopeTooltip: watches
                                .map((watch) => watch.repository)
                                .join('\n'),
                            refreshing: monitor.refreshing,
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
          link: Color(0xff0969da),
        );

  final bool dark;
  final Color border;
  final Color headerBackground;
  final Color hover;
  final Color text;
  final Color muted;
  final Color open;
  final Color link;
}

class _BoxHeader extends StatelessWidget {
  const _BoxHeader({
    required this.palette,
    required this.count,
    required this.filterLabel,
    required this.filterStatus,
    required this.scope,
    required this.scopeTooltip,
    required this.refreshing,
  });

  final _GitHubPalette palette;
  final int? count;
  final String? filterLabel;
  final String? filterStatus;
  final String scope;
  final String scopeTooltip;
  final bool refreshing;

  @override
  Widget build(BuildContext context) {
    return Container(
      color: palette.headerBackground,
      padding: const EdgeInsets.fromLTRB(14, 9, 14, 9),
      child: Row(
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
            _CounterPill(count: count!, palette: palette),
          ],
          if (filterLabel != null) ...[
            const SizedBox(width: 10),
            Icon((filterStatus ?? '').icon, size: 14, color: palette.muted),
            const SizedBox(width: 4),
            Text(
              filterLabel!,
              style: TextStyle(color: palette.muted, fontSize: 13),
            ),
          ],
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
          if (refreshing) ...[
            const SizedBox(width: 8),
            const SizedBox.square(
              dimension: 13,
              child: CircularProgressIndicator(strokeWidth: 2),
            ),
          ],
        ],
      ),
    );
  }
}

class _CounterPill extends StatelessWidget {
  const _CounterPill({required this.count, required this.palette});

  final int count;
  final _GitHubPalette palette;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 1),
    decoration: BoxDecoration(
      color: palette.dark ? const Color(0x33656c76) : const Color(0x26818b98),
      borderRadius: BorderRadius.circular(10),
    ),
    child: Text(
      '$count',
      style: TextStyle(
        color: palette.text,
        fontSize: 12,
        fontWeight: FontWeight.w500,
      ),
    ),
  );
}

class _RepoHeader extends StatelessWidget {
  const _RepoHeader({required this.repository, required this.palette});

  final String repository;
  final _GitHubPalette palette;

  @override
  Widget build(BuildContext context) => Container(
    color: palette.headerBackground,
    padding: const EdgeInsets.fromLTRB(14, 7, 14, 7),
    child: Row(
      children: [
        Icon(Icons.book_outlined, size: 14, color: palette.muted),
        const SizedBox(width: 6),
        Text(
          repository,
          style: TextStyle(
            color: palette.text,
            fontWeight: FontWeight.w600,
            fontSize: 13,
          ),
        ),
      ],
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
                child: Icon(Icons.adjust, size: 16, color: palette.open),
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
                    if (issue.labels.isNotEmpty || status != null) ...[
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
                          if (status != null)
                            _StatusPill(status: status, palette: palette),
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

/// Project status (Todo / In review…), shown as a neutral outlined pill.
class _StatusPill extends StatelessWidget {
  const _StatusPill({required this.status, required this.palette});

  final String status;
  final _GitHubPalette palette;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 1),
    decoration: BoxDecoration(
      border: Border.all(color: palette.border),
      borderRadius: BorderRadius.circular(12),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(status.icon, size: 12, color: palette.muted),
        const SizedBox(width: 4),
        Text(
          status.statusLabel,
          style: TextStyle(
            color: palette.muted,
            fontSize: 12,
            fontWeight: FontWeight.w500,
            height: 1.4,
          ),
        ),
      ],
    ),
  );
}
