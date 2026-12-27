import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../github_issues.dart';
import '../issue_monitor.dart';
import '../view_settings.dart';
import '../watch_store.dart';
import 'context_menu.dart';
import 'github_link.dart';
import 'issue_card.dart';
import 'issue_list_page.dart';
import 'label_filter_page.dart';
import 'refresh_control.dart';
import 'settings_page.dart';
import 'status_style.dart';
import 'toast.dart';
import 'watches_page.dart';

class Dashboard extends StatefulWidget {
  const Dashboard({
    super.key,
    required this.monitor,
    required this.github,
    required this.store,
    this.hiddenStatuses = const {},
    required this.settings,
    this.contextMenu = const NativeContextMenu(),
  });

  final IssueMonitor monitor;
  final GitHubIssues github;
  final WatchStore store;
  final Set<String> hiddenStatuses;
  final ValueNotifier<ViewSettings> settings;

  /// Right-click menus; replaced by a fake in tests.
  final ContextMenu contextMenu;

  @override
  State<Dashboard> createState() => _DashboardState();
}

class _DashboardState extends State<Dashboard> {
  late final _hiddenStatuses = {...widget.hiddenStatuses};
  final _collapsed = <String>{};

  /// Temporary, unsaved tag toggles per card: whether "All tags" was
  /// expanded into pills, and which tags are switched off. Cleared by the
  /// tag row's x, or when the card's saved tags change.
  final _tagViews = <String, ({bool expanded, Set<String> off})>{};

  void _toggleTag(String cardKey, String tag) => setState(() {
    final view = _tagViews[cardKey] ?? (expanded: false, off: <String>{});
    final off = {...view.off};
    if (!off.remove(tag)) off.add(tag);
    _tagViews[cardKey] = (expanded: view.expanded, off: off);
    if (!view.expanded && off.isEmpty) _tagViews.remove(cardKey);
  });

  /// Tags shown per repo on the all-issues page: the union of the repo's
  /// watches, or every issue when any of them watches All tags.
  Map<String, Set<String>> get _labelFilters {
    final filters = <String, Set<String>?>{};
    for (final watch in widget.monitor.watches) {
      final key = watch.repoKey;
      filters[key] = !filters.containsKey(key)
          ? watch.labels
          : filters[key] == null || watch.labels == null
          ? null
          : {...filters[key]!, ...watch.labels!};
    }
    return {for (final entry in filters.entries) entry.key: ?entry.value};
  }

  // Cards are addressed by position: the same repo + tags may be watched
  // more than once, so a watch's value alone does not identify its card.

  /// Adds a card on the repo of card [index] for [labels], right below it.
  Future<String?> _addWatch(int index, Set<String>? labels) async {
    final current = widget.monitor.watches;
    if (index >= current.length) return 'That card no longer exists.';
    final watches = List.of(current)
      ..insert(index + 1, IssueWatch.tagged(current[index].repository, labels));
    widget.monitor.replaceWatches(watches);
    try {
      await widget.store.save(watches);
      return null;
    } on Exception {
      return 'Unable to save the new card.';
    }
  }

  /// Saves new tags for card [index] (from its tag list).
  void _setLabels(int index, Set<String>? labels) {
    final current = widget.monitor.watches;
    if (index >= current.length) return;
    final watches = List.of(current)
      ..[index] = IssueWatch.tagged(current[index].repository, labels);
    _save(watches, 'Unable to save the watch tags.');
  }

  /// Removes card [index].
  void _removeWatch(int index) {
    final current = widget.monitor.watches;
    if (index >= current.length) return;
    final removed = current[index];
    _save(List.of(current)..removeAt(index), 'Unable to remove the card.');
    showToast(context, 'Removed ${removed.repoName} · ${removed.labelsLabel}');
  }

  void _save(List<IssueWatch> watches, String error) {
    widget.monitor.replaceWatches(watches);
    widget.store.save(watches).catchError((Object _) {
      if (mounted) showToast(context, error);
    });
  }

  /// Sirius-style card context menu: Clone, Add by tags, Remove.
  /// Sirius-style card context menu (native macOS menu): Clone,
  /// Add by tags…, Remove.
  void _showCardMenu(
    BuildContext context,
    int index,
    List<GitHubIssue> issues,
  ) {
    final watch = widget.monitor.watches[index];
    widget.contextMenu.show([
      // Same repo and tags, right below this card.
      (label: 'Clone', onSelected: () => _addWatch(index, watch.labels)),
      (
        label: 'Add by tags…',
        onSelected: () {
          if (!context.mounted) return;
          openAddByTags(
            context,
            repository: watch.repository,
            issues: issues,
            onAdd: (labels) => _addWatch(index, labels),
          );
        },
      ),
      null,
      (label: 'Remove', onSelected: () => _removeWatch(index)),
    ]);
  }

  void _toggleStatus(String status) {
    setState(() {
      if (!_hiddenStatuses.remove(status)) _hiddenStatuses.add(status);
    });
    // Best effort: a failed write only loses the filter for the next launch.
    widget.store.saveHiddenStatuses({..._hiddenStatuses}).ignore();
  }

  Future<void> _moveRepository(int oldIndex, int newIndex) async {
    final watches = widget.monitor.moveWatch(oldIndex, newIndex);
    try {
      await widget.store.save(watches);
    } on Exception {
      if (mounted) showToast(context, 'Unable to save the new card order.');
    }
  }

  void _openSettings() {
    Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => SettingsPage(settings: widget.settings),
      ),
    );
  }

  void _openWatches() => Navigator.of(context).push<void>(
    MaterialPageRoute(
      builder: (_) => WatchesPage(
        github: widget.github,
        monitor: widget.monitor,
        store: widget.store,
      ),
    ),
  );

  void _addNewWatch() => openAddWatch(
    context,
    github: widget.github,
    monitor: widget.monitor,
    store: widget.store,
  );

  @override
  Widget build(BuildContext context) {
    final monitor = widget.monitor;
    final theme = Theme.of(context);
    final dark = theme.brightness == Brightness.dark;
    // Navy-tinted bars to set Polaris apart from Sirius.
    final toolbar = dark ? const Color(0xff121a26) : const Color(0xfff7f9fc);
    final footer = dark ? const Color(0xff16202e) : const Color(0xfff7f9fc);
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
          listenable: Listenable.merge([monitor, widget.settings]),
          builder: (context, _) {
            final repositories = monitor.repositories;
            final repoList = repositories.toList();
            final watchList = monitor.watches;
            // Identical watches are allowed; number them so each card keeps
            // its own key.
            final cardKeys = <String>[];
            for (final (index, watch) in watchList.indexed) {
              final repeat = watchList
                  .take(index)
                  .where((other) => other == watch)
                  .length;
              cardKeys.add('${watch.cardKey}~$repeat');
            }
            // Temporary tag toggles end with their card.
            _tagViews.removeWhere((key, _) => !cardKeys.contains(key));
            final statuses = monitor.statuses;
            final hiddenStatuses = _hiddenStatuses.intersection(statuses);
            final total = monitor.countFor();
            final failures = repositories
                .where((repo) => repo.error != null)
                .toList();
            final lastRefresh = monitor.lastCompleteRefresh;
            final intervalLabel = switch (monitor.interval) {
              null => 'Auto-refresh off',
              final interval => 'Refreshes every ${interval.inMinutes} min',
            };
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
                            interval: monitor.interval,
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
                                if (repositories.isEmpty)
                                  Padding(
                                    padding: const EdgeInsets.symmetric(
                                      vertical: 30,
                                    ),
                                    child: Center(
                                      child: OutlinedButton.icon(
                                        icon: const Icon(Icons.add),
                                        onPressed: _addNewWatch,
                                        label: const Text('Add Watch'),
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
                            itemCount: watchList.length,
                            onReorder: _moveRepository,
                            proxyDecorator: (child, _, _) => Material(
                              type: MaterialType.transparency,
                              child: child,
                            ),
                            itemBuilder: (context, index) {
                              final watch = watchList[index];
                              final repoKey = watch.repoKey;
                              final cardKey = cardKeys[index];
                              final labelFilter = watch.labels;
                              final repoResult = monitor.resultFor(watch);
                              final repoIssues =
                                  repoResult.snapshot?.issues ??
                                  const <GitHubIssue>[];
                              final menuIssues = [
                                for (final issue in repoIssues)
                                  if (!hiddenStatuses.contains(
                                    issue.status ?? '',
                                  ))
                                    issue,
                              ];
                              // Pills on the tag row: the saved tags, or
                              // every tag once "All tags" is expanded.
                              final view = _tagViews[cardKey];
                              final off = view?.off ?? const <String>{};
                              final names = switch (labelFilter) {
                                final saved? =>
                                  saved.toList()..sort(
                                    (a, b) => a.isEmpty != b.isEmpty
                                        ? (a.isEmpty ? 1 : -1)
                                        : a.toLowerCase().compareTo(
                                            b.toLowerCase(),
                                          ),
                                  ),
                                null when view?.expanded == true => [
                                  for (final option in tagOptionsFor(
                                    menuIssues,
                                  ))
                                    option.name,
                                ],
                                null => null,
                              };
                              // All tags with nothing switched off stays
                              // "every issue", so new and unlabeled issues
                              // keep counting.
                              final tagFilter =
                                  names == null ||
                                      (labelFilter == null && off.isEmpty)
                                  ? labelFilter
                                  : {
                                      for (final name in names)
                                        if (!off.contains(name)) name,
                                    };
                              return GestureDetector(
                                key: ValueKey(cardKey),
                                onSecondaryTap: () =>
                                    _showCardMenu(context, index, menuIssues),
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                    vertical: 4,
                                  ),
                                  child: IssueCard(
                                    reorderIndex: index,
                                    cardHeight:
                                        widget.settings.value.cardHeight,
                                    showCounts:
                                        widget.settings.value.showCounts,
                                    repo: repoResult.withLabels(tagFilter),
                                    allIssues: repoIssues,
                                    labelFilter: labelFilter,
                                    tagFilter: tagFilter,
                                    tagPills: names == null
                                        ? null
                                        : [
                                            for (final name in names)
                                              (
                                                name: name,
                                                enabled: !off.contains(name),
                                              ),
                                          ],
                                    onTagTap: (tag) => _toggleTag(cardKey, tag),
                                    onAllTagsTap: () => setState(
                                      () => _tagViews[cardKey] = (
                                        expanded: true,
                                        off: <String>{},
                                      ),
                                    ),
                                    onTagReset: view == null
                                        ? null
                                        : () => setState(
                                            () => _tagViews.remove(cardKey),
                                          ),
                                    onLabelFilter: (labels) =>
                                        _setLabels(index, labels),
                                    onAddWatch: (labels) =>
                                        _addWatch(index, labels),
                                    cardedTags: {
                                      for (final other in watchList)
                                        if (other.repoKey == repoKey &&
                                            other.labels?.length == 1)
                                          other.labels!.single,
                                    },
                                    watches: [watch],
                                    hiddenStatuses: hiddenStatuses,
                                    collapsed: _collapsed.contains(cardKey),
                                    onOpenGitHub: (url) => openGitHubLink(
                                      context,
                                      widget.github,
                                      url,
                                    ),
                                    onCollapse: () => setState(() {
                                      if (!_collapsed.remove(cardKey)) {
                                        _collapsed.add(cardKey);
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
                                              labelFilters: {
                                                repoKey: ?tagFilter,
                                              },
                                            ),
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
                  if (failures.isNotEmpty) _RefreshWarning(failures: failures),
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
                                                        labelFilters: {
                                                          ..._labelFilters,
                                                        },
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
                                      style: _siriusText(
                                        context,
                                        TextStyle(
                                          color: onFooter,
                                          fontSize: 12,
                                          fontWeight: FontWeight.w500,
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  refreshInfo,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: _siriusText(
                                    context,
                                    TextStyle(
                                      color: footerSecondary,
                                      fontSize: 10,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          // Like Sirius' bottom bar: Watches list, Settings.
                          for (final (icon, tip, onTap) in [
                            (
                              Icons.visibility_outlined,
                              'Watches',
                              _openWatches,
                            ),
                            (Icons.settings, 'Settings', _openSettings),
                          ]) ...[
                            const SizedBox(width: 12),
                            Tooltip(
                              message: tip,
                              child: InkResponse(
                                onTap: onTap,
                                radius: 18,
                                child: Padding(
                                  padding: const EdgeInsets.all(2),
                                  child: Icon(icon, size: 22, color: onFooter),
                                ),
                              ),
                            ),
                          ],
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

/// [style] without Material 3's fixed 1.43 line height. Sirius runs
/// Material 2, whose body text uses the font's natural line height, so its
/// two status lines sit closer together.
TextStyle _siriusText(BuildContext context, TextStyle style) {
  final base = DefaultTextStyle.of(context).style;
  return TextStyle(
    inherit: false,
    fontFamily: base.fontFamily,
    fontFamilyFallback: base.fontFamilyFallback,
    letterSpacing: base.letterSpacing,
    textBaseline: base.textBaseline,
  ).merge(style);
}

class _RefreshWarning extends StatelessWidget {
  const _RefreshWarning({required this.failures});

  final List<WatchedIssues> failures;

  // Red for account / setup problems, yellow for network problems.
  static const _accountBackground = Color(0xffb42318);
  static const _accountForeground = Colors.white;
  static const _networkBackground = Color(0xffd4a72c);
  static const _networkForeground = Color(0xff1f1300);

  @override
  Widget build(BuildContext context) {
    final issues = failures.map((group) => group.failure!).toList()
      ..sort(
        (a, b) =>
            (b.isAccountIssue ? 1 : 0).compareTo(a.isAccountIssue ? 1 : 0),
      );
    final account = issues.first.isAccountIssue;
    final foreground = account ? _accountForeground : _networkForeground;
    final summary = issues
        .map((failure) => failure.summary)
        .toSet()
        .join(' · ');
    final details = issues.map((failure) => failure.message).toSet().join('\n');
    final showingPrevious = failures.any((group) => group.snapshot != null);
    return Tooltip(
      message: showingPrevious
          ? '$details\nFailed groups show their last results.'
          : details,
      child: Container(
        color: account ? _accountBackground : _networkBackground,
        padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 4),
        child: Row(
          children: [
            Icon(
              account ? Icons.error_outline : Icons.wifi_off,
              color: foreground,
              size: 14,
            ),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                summary,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: foreground,
                  fontSize: 11,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
