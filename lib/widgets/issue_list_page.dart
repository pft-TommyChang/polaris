import 'package:flutter/material.dart';

import '../github_issues.dart';
import '../issue_monitor.dart';
import 'github_link.dart';
import 'status_style.dart';

class IssueListPage extends StatelessWidget {
  const IssueListPage({
    super.key,
    required this.monitor,
    required this.github,
    required this.watch,
    this.hiddenStatuses = const {},
  });

  final IssueMonitor monitor;
  final GitHubIssues github;
  final IssueWatch watch;
  final Set<String> hiddenStatuses;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: monitor,
      builder: (context, _) {
        final group = monitor.resultFor(watch);
        final snapshot = group.snapshot?.withoutStatuses(hiddenStatuses);
        final error = group.error;
        final scheme = Theme.of(context).colorScheme;

        return Scaffold(
          appBar: AppBar(
            title: Text(switch (watch.assignee) {
              null => 'Open Issues',
              '' => '未指派',
              final assignee => assignee,
            }),
            actions: [
              TextButton.icon(
                onPressed: () => openGitHubLink(
                  context,
                  github,
                  watch.urlWithoutStatuses(hiddenStatuses),
                ),
                icon: const Icon(Icons.open_in_new, size: 16),
                label: const Text('GitHub 查詢'),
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
                          ? '已篩選狀態'
                          : watch.statusLabel,
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                    const SizedBox(width: 9),
                    if (snapshot != null) Text('${snapshot.count} 隻 Issue'),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Tooltip(
                        message: watch.repository,
                        child: Text(
                          watch.repoName,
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
                    snapshot == null ? error : '$error 顯示上次結果。',
                    style: TextStyle(color: scheme.onErrorContainer),
                  ),
                ),
              if (snapshot == null)
                Expanded(
                  child: Center(
                    child: Text(
                      error == null ? '正在讀取 Issue…' : '目前無法讀取這組 Issue。',
                    ),
                  ),
                )
              else if (snapshot.issues.isEmpty)
                const Expanded(child: Center(child: Text('沒有符合條件的開放 Issue。')))
              else
                Expanded(
                  child: ListView.separated(
                    itemCount: snapshot.issues.length,
                    separatorBuilder: (_, _) =>
                        const Divider(height: 1, indent: 16, endIndent: 16),
                    itemBuilder: (context, index) {
                      final issue = snapshot.issues[index];
                      final date = MaterialLocalizations.of(
                        context,
                      ).formatCompactDate(issue.updatedAt);
                      final metadata = [
                        (issue.status ?? '').statusLabel,
                        issue.assignees.isEmpty
                            ? '未指派'
                            : issue.assignees.join(', '),
                        date,
                        ...issue.labels,
                      ].join(' · ');
                      return ListTile(
                        onTap: () => openGitHubLink(
                          context,
                          github,
                          issue.urlFor(watch.repository),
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
