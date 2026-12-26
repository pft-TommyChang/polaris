import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../github_issues.dart';
import '../issue_monitor.dart';
import '../watch_store.dart';
import 'github_link.dart';
import 'issue_card.dart';
import 'issue_list_page.dart';
import 'refresh_control.dart';
import 'settings_page.dart';
import 'status_style.dart';

class Dashboard extends StatefulWidget {
  const Dashboard({
    super.key,
    required this.monitor,
    required this.github,
    required this.store,
  });

  final IssueMonitor monitor;
  final GitHubIssues github;
  final WatchStore store;

  @override
  State<Dashboard> createState() => _DashboardState();
}

class _DashboardState extends State<Dashboard> {
  final _hiddenStatuses = <String>{};
  final _collapsed = <String>{};

  void _toggleStatus(String status) {
    setState(() {
      if (!_hiddenStatuses.remove(status)) _hiddenStatuses.add(status);
    });
  }

  void _openSettings() {
    Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => SettingsPage(
          github: widget.github,
          monitor: widget.monitor,
          store: widget.store,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final monitor = widget.monitor;
    final theme = Theme.of(context);
    final dark = theme.brightness == Brightness.dark;
    final toolbar = dark ? const Color(0xff191919) : const Color(0xfff7f9fc);
    final footer = dark ? const Color(0xff212121) : const Color(0xfff7f9fc);

    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.keyR, meta: true):
            monitor.refresh,
      },
      child: Focus(
        autofocus: true,
        child: ListenableBuilder(
          listenable: monitor,
          builder: (context, _) {
            final repositories = monitor.repositories;
            final statuses = monitor.statuses;
            final hiddenStatuses = _hiddenStatuses.intersection(statuses);
            final total = monitor.countFor();
            final failures = repositories
                .where((repo) => repo.error != null)
                .toList();
            final lastRefresh = monitor.lastCompleteRefresh;
            final intervalLabel = '每 ${IssueMonitor.interval.inMinutes} 分鐘更新';
            final localizations = MaterialLocalizations.of(context);
            final labelTime = lastRefresh == null
                ? '—'
                : localizations.formatTimeOfDay(
                    TimeOfDay.fromDateTime(lastRefresh),
                    alwaysUse24HourFormat: true,
                  );
            final refreshInfo = switch ((
              monitor.refreshing,
              failures.isNotEmpty,
              lastRefresh,
            )) {
              (true, _, _) => '正在更新 GitHub Issues…',
              (false, true, null) => '有 ${failures.length} 個 repo 更新失敗',
              (false, true, _) => '部分更新失敗 · 完整更新 $labelTime',
              (false, false, null) => intervalLabel,
              (false, false, _) => '更新於 $labelTime · $intervalLabel',
            };

            return Scaffold(
              body: Column(
                children: [
                  Material(
                    color: toolbar,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 6,
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: Material(
                              type: MaterialType.transparency,
                              clipBehavior: Clip.hardEdge,
                              child: SingleChildScrollView(
                                scrollDirection: Axis.horizontal,
                                child: Row(
                                  children: [
                                    for (final status in statuses)
                                      StatusPill.toggle(
                                        key: ValueKey('status-toggle-$status'),
                                        status: status,
                                        count: monitor.countFor(status),
                                        enabled: !hiddenStatuses.contains(
                                          status,
                                        ),
                                        onTap: () => _toggleStatus(status),
                                      ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 6),
                          RefreshControl(
                            nextAutoRefresh: monitor.nextAutoRefresh,
                            refreshing: monitor.refreshing,
                            onRefresh: monitor.refresh,
                          ),
                        ],
                      ),
                    ),
                  ),
                  Expanded(
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.fromLTRB(12, 4, 12, 4),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          if (failures.isNotEmpty)
                            Padding(
                              padding: const EdgeInsets.only(bottom: 8),
                              child: _RefreshWarning(failures: failures),
                            ),
                          if (repositories.isEmpty)
                            Padding(
                              padding: const EdgeInsets.symmetric(vertical: 30),
                              child: Center(
                                child: OutlinedButton.icon(
                                  icon: const Icon(Icons.settings_outlined),
                                  onPressed: _openSettings,
                                  label: const Text('設定監控項目'),
                                ),
                              ),
                            ),
                          for (final repo in repositories)
                            Padding(
                              key: ValueKey(repo.watch.repoKey),
                              padding: const EdgeInsets.symmetric(vertical: 4),
                              child: IssueCard(
                                repo: repo,
                                watches: monitor.watches
                                    .where(
                                      (watch) =>
                                          watch.repoKey == repo.watch.repoKey,
                                    )
                                    .toList(),
                                hiddenStatuses: hiddenStatuses,
                                collapsed: _collapsed.contains(
                                  repo.watch.repoKey,
                                ),
                                onOpenGitHub: (url) =>
                                    openGitHubLink(context, widget.github, url),
                                onCollapse: () => setState(() {
                                  if (!_collapsed.remove(repo.watch.repoKey)) {
                                    _collapsed.add(repo.watch.repoKey);
                                  }
                                }),
                                onOpenGroup: (watch, hidden) =>
                                    Navigator.of(context).push<void>(
                                      MaterialPageRoute<void>(
                                        builder: (_) => IssueListPage(
                                          monitor: monitor,
                                          github: widget.github,
                                          watch: watch,
                                          hiddenStatuses: hidden,
                                        ),
                                      ),
                                    ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                  Material(
                    color: footer,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 15,
                        vertical: 8,
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Text(
                                  'GitHub Issue Monitor',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(fontWeight: FontWeight.w600),
                                ),
                                Text(
                                  refreshInfo,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: theme.textTheme.labelMedium?.copyWith(
                                    color: theme.colorScheme.onSurfaceVariant,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 8),
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.end,
                            children: [
                              Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    Icons.folder_outlined,
                                    size: 16,
                                    color: theme.colorScheme.onSurfaceVariant,
                                  ),
                                  const SizedBox(width: 5),
                                  Text('${repositories.length} 個 repo'),
                                ],
                              ),
                              if (total != null)
                                Text(
                                  '$total 隻 open issue',
                                  style: theme.textTheme.labelMedium,
                                ),
                            ],
                          ),
                          const SizedBox(width: 6),
                          IconButton(
                            tooltip: '監控設定',
                            onPressed: _openSettings,
                            icon: const Icon(Icons.settings_outlined),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}

class _RefreshWarning extends StatelessWidget {
  const _RefreshWarning({required this.failures});

  final List<WatchedIssues> failures;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final messages = failures.map((group) => group.error!).toSet().join(' ');
    final showingPrevious = failures.any((group) => group.snapshot != null);
    return Container(
      decoration: BoxDecoration(
        color: scheme.errorContainer,
        borderRadius: BorderRadius.circular(8),
      ),
      padding: const EdgeInsets.all(9),
      child: Row(
        children: [
          Icon(Icons.info_outline, color: scheme.onErrorContainer, size: 18),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              showingPrevious ? '$messages 失敗的分組保留上次結果。' : messages,
              style: TextStyle(color: scheme.onErrorContainer, fontSize: 12),
            ),
          ),
        ],
      ),
    );
  }
}
