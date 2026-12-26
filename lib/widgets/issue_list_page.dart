import 'dart:convert';

import 'package:flutter/material.dart';

import '../github_issues.dart';
import '../issue_monitor.dart';
import 'github_link.dart';
import 'status_style.dart';

class IssueListPage extends StatelessWidget {
  IssueListPage({
    super.key,
    required this.monitor,
    required this.github,
    required IssueWatch watch,
    this.hiddenStatuses = const {},
  }) : watches = [watch];

  /// Every open issue across [watches], grouped under a header per repo.
  const IssueListPage.all({
    super.key,
    required this.monitor,
    required this.github,
    required this.watches,
    this.hiddenStatuses = const {},
  });

  final IssueMonitor monitor;
  final GitHubIssues github;
  final List<IssueWatch> watches;
  final Set<String> hiddenStatuses;

  /// GitHub search for the page; spans every repo when there are several.
  Uri get _searchUrl {
    if (watches.length == 1) {
      return watches.single.urlWithoutStatuses(hiddenStatuses);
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
            if (group.result.snapshot?.withoutStatuses(hiddenStatuses)
                case final snapshot? when snapshot.issues.isNotEmpty)
              (repository: group.watch.repository, issues: snapshot.issues),
        ];
        final snapshot = loaded ? sections : null;
        final count = sections.fold(
          0,
          (int total, section) => total + section.issues.length,
        );
        final errors = {for (final group in groups) ?group.result.error};
        final error = errors.isEmpty ? null : errors.join(' ');
        final scheme = Theme.of(context).colorScheme;
        final rows = [
          for (final section in sections) ...[
            if (grouped) (repository: section.repository, issue: null),
            for (final issue in section.issues)
              (repository: section.repository, issue: issue),
          ],
        ];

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
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 5, 16, 11),
                child: Row(
                  children: [
                    Icon(
                      (watch.status ?? '').icon,
                      size: 17,
                      color: (watch.status ?? '').colorFor(context),
                    ),
                    const SizedBox(width: 7),
                    Text(
                      watch.status == null && hiddenStatuses.isNotEmpty
                          ? 'Filtered statuses'
                          : watch.statusLabel,
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                    const SizedBox(width: 9),
                    if (snapshot != null) Text(plural(count, 'issue')),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Tooltip(
                        message: watches
                            .map((watch) => watch.repository)
                            .join('\n'),
                        child: Text(
                          grouped
                              ? plural(watches.length, 'repo')
                              : watch.repoName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          textAlign: TextAlign.end,
                          style: TextStyle(color: scheme.onSurfaceVariant),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    if (monitor.refreshing)
                      const SizedBox.square(
                        dimension: 15,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      ),
                  ],
                ),
              ),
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
              if (snapshot == null)
                Expanded(
                  child: Center(
                    child: Text(
                      error == null
                          ? 'Loading issues…'
                          : 'Unable to load these issues.',
                    ),
                  ),
                )
              else if (rows.isEmpty)
                const Expanded(
                  child: Center(child: Text('No matching open issues.')),
                )
              else
                Expanded(
                  child: ListView.separated(
                    itemCount: rows.length,
                    separatorBuilder: (_, _) =>
                        const Divider(height: 1, indent: 16, endIndent: 16),
                    itemBuilder: (context, index) {
                      final (:repository, :issue) = rows[index];
                      if (issue == null) {
                        return Padding(
                          padding: const EdgeInsets.fromLTRB(16, 14, 16, 6),
                          child: Text(
                            repository.split('/').last,
                            style: const TextStyle(fontWeight: FontWeight.w700),
                          ),
                        );
                      }
                      final date = MaterialLocalizations.of(
                        context,
                      ).formatCompactDate(issue.updatedAt);
                      final metadata = [
                        (issue.status ?? '').statusLabel,
                        issue.assignees.isEmpty
                            ? 'New'
                            : issue.assignees.join(', '),
                        date,
                        ...issue.labels,
                      ].join(' · ');
                      return ListTile(
                        onTap: () => openGitHubLink(
                          context,
                          github,
                          issue.urlFor(repository),
                        ),
                        title: Text('#${issue.number}  ${issue.title}'),
                        subtitle: Text(
                          metadata,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        trailing: const Icon(Icons.open_in_new, size: 16),
                      );
                    },
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}
