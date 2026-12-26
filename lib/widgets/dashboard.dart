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
    this.hiddenStatuses = const {},
  });

  final IssueMonitor monitor;
  final GitHubIssues github;
  final WatchStore store;
  final Set<String> hiddenStatuses;

  @override
  State<Dashboard> createState() => _DashboardState();
}

class _DashboardState extends State<Dashboard> {
  late final _hiddenStatuses = {...widget.hiddenStatuses};
  final _collapsed = <String>{};

  void _toggleStatus(String status) {
    setState(() {
      if (!_hiddenStatuses.remove(status)) _hiddenStatuses.add(status);
    });
    // Best effort: a failed write only loses the filter for the next launch.
    widget.store.saveHiddenStatuses({..._hiddenStatuses}).ignore();
  }

  Future<void> _moveRepository(int oldIndex, int newIndex) async {
    final watches = widget.monitor.moveRepository(oldIndex, newIndex);
    try {
      await widget.store.save(watches);
    } on Exception {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Unable to save the new card order.')),
      );
    }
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
    // Sirius bottom bar colors.
    final footer = dark ? Colors.grey.shade900 : const Color(0xfff7f9fc);
    final onFooter = dark ? Colors.white : const Color(0xff132033);
    final footerSecondary = dark ? Colors.white70 : const Color(0xff56657a);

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
            final repoList = repositories.toList();
            final statuses = monitor.statuses;
            final hiddenStatuses = _hiddenStatuses.intersection(statuses);
            final total = monitor.countFor();
            final failures = repositories
                .where((repo) => repo.error != null)
                .toList();
            final lastRefresh = monitor.lastCompleteRefresh;
            final intervalLabel =
                'Refreshes every ${IssueMonitor.interval.inMinutes} min';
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
              (true, _, _) => 'Refreshing GitHub issues…',
              (false, true, null) =>
                '${plural(failures.length, 'repo')} failed to refresh',
              (false, true, _) =>
                'Partial refresh failed · Last full refresh $labelTime',
              (false, false, null) => intervalLabel,
              (false, false, _) => 'Updated $labelTime · $intervalLabel',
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
                          Flexible(
                            child: Align(
                              alignment: Alignment.centerLeft,
                              child: StatusFilterMenu(
                                statuses: statuses,
                                hidden: hiddenStatuses,
                                countFor: monitor.countFor,
                                onToggle: _toggleStatus,
                              ),
                            ),
                          ),
                          const SizedBox(width: 6),
                          RefreshControl(
                            nextAutoRefresh: monitor.nextAutoRefresh,
                            lastRefresh: monitor.lastCompleteRefresh,
                            refreshing: monitor.refreshing,
                            onRefresh: monitor.refresh,
                          ),
                        ],
                      ),
                    ),
                  ),
                  Expanded(
                    child: CustomScrollView(
                      slivers: [
                        SliverPadding(
                          padding: const EdgeInsets.fromLTRB(12, 4, 12, 0),
                          sliver: SliverToBoxAdapter(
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
                                    padding: const EdgeInsets.symmetric(
                                      vertical: 30,
                                    ),
                                    child: Center(
                                      child: OutlinedButton.icon(
                                        icon: const Icon(
                                          Icons.settings_outlined,
                                        ),
                                        onPressed: _openSettings,
                                        label: const Text('Set Up Watches'),
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        ),
                        SliverPadding(
                          padding: const EdgeInsets.fromLTRB(12, 0, 12, 4),
                          sliver: SliverReorderableList(
                            itemCount: repoList.length,
                            onReorder: _moveRepository,
                            proxyDecorator: (child, _, _) => Material(
                              type: MaterialType.transparency,
                              child: child,
                            ),
                            itemBuilder: (context, index) {
                              final repo = repoList[index];
                              return Padding(
                                key: ValueKey(repo.watch.repoKey),
                                padding: const EdgeInsets.symmetric(
                                  vertical: 4,
                                ),
                                child: IssueCard(
                                  reorderIndex: index,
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
                                  onOpenGitHub: (url) => openGitHubLink(
                                    context,
                                    widget.github,
                                    url,
                                  ),
                                  onCollapse: () => setState(() {
                                    if (!_collapsed.remove(
                                      repo.watch.repoKey,
                                    )) {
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
                              );
                            },
                          ),
                        ),
                      ],
                    ),
                  ),
                  Material(
                    color: footer,
                    // Same metrics as Sirius' StatusBar / StatusInfoBar.
                    child: Container(
                      height: 45,
                      padding: const EdgeInsets.symmetric(horizontal: 15),
                      child: Row(
                        children: [
                          Expanded(
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Tooltip(
                                  message: 'View all open issues',
                                  child: InkWell(
                                    onTap: repoList.isEmpty
                                        ? null
                                        : () =>
                                              Navigator.of(context).push<void>(
                                                MaterialPageRoute<void>(
                                                  builder: (_) =>
                                                      IssueListPage.all(
                                                        monitor: monitor,
                                                        github: widget.github,
                                                        watches: [
                                                          for (final repo
                                                              in repoList)
                                                            repo.watch,
                                                        ],
                                                        hiddenStatuses:
                                                            hiddenStatuses,
                                                      ),
                                                ),
                                              ),
                                    child: Text(
                                      [
                                        plural(repositories.length, 'repo'),
                                        if (total != null)
                                          plural(total, 'open issue'),
                                      ].join(' · '),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        color: onFooter,
                                        fontSize: 12,
                                        fontWeight: FontWeight.w500,
                                      ),
                                    ),
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  refreshInfo,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    color: footerSecondary,
                                    fontSize: 10,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 12),
                          Tooltip(
                            message: 'Watch settings',
                            child: InkResponse(
                              onTap: _openSettings,
                              radius: 18,
                              child: Padding(
                                padding: const EdgeInsets.all(2),
                                child: Icon(
                                  Icons.settings,
                                  size: 22,
                                  color: onFooter,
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
              showingPrevious
                  ? '$messages Failed groups show their last results.'
                  : messages,
              style: TextStyle(color: scheme.onErrorContainer, fontSize: 12),
            ),
          ),
        ],
      ),
    );
  }
}
