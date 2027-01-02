import 'dart:convert';
import 'dart:io';
import 'dart:async';

import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';

import '../github_issues.dart';
import '../issue_monitor.dart';
import '../my_work.dart';
import '../native_window.dart';
import '../role_teams.dart';
import '../seen_unassigned.dart';
import '../issue_list_html.dart';
import '../label_table.dart';
import '../view_settings.dart';
import '../watch_store.dart';
import 'account_chip.dart';
import 'context_menu.dart';
import 'github_help.dart';
import 'github_link.dart';
import 'issue_card.dart';
import 'refresh_control.dart';
import 'assignee_check_page.dart';
import 'settings_page.dart';
import 'role_filter_button.dart';
import 'status_style.dart';
import 'toast.dart';
import 'update_flow.dart';
import 'watches_page.dart';
import 'work_counters.dart';

class Dashboard extends StatefulWidget {
  const Dashboard({
    super.key,
    required this.monitor,
    required this.github,
    required this.store,
    this.hiddenStatuses = const {},
    required this.settings,
    this.contextMenu = const NativeContextMenu(),
    this.signInCheckInterval = const Duration(seconds: 30),
    this.updateCheckDelay = const Duration(seconds: 5),
  });

  final IssueMonitor monitor;
  final GitHubIssues github;
  final WatchStore store;

  /// Saved hidden statuses; null = never chosen (every status shows).
  final Set<String>? hiddenStatuses;
  final ValueNotifier<ViewSettings> settings;

  /// Right-click menus; replaced by a fake in tests.
  final ContextMenu contextMenu;

  /// How often to look for a fresh gh sign-in while signed out.
  final Duration signInCheckInterval;

  /// The automatic update check runs this long after launch (once the
  /// window is up), then every [updateCheckInterval].
  final Duration updateCheckDelay;

  static const updateCheckInterval = Duration(days: 1);

  @override
  State<Dashboard> createState() => _DashboardState();
}

class _DashboardState extends State<Dashboard> {
  static const _toolbarHeight = 40.0;

  // Best effort: a failed write only loses the filter for the next launch.
  late final _statusFilter = StatusFilter(
    widget.hiddenStatuses == null ? null : {...widget.hiddenStatuses!},
    onChanged: (hidden) => widget.store.saveHiddenStatuses(hidden).ignore(),
  );

  /// The gh account shown in the toolbar.
  late Future<GitHubUser> _account = _loadAccount();

  /// Each role's team members: the toolbar's role filter and the cards'
  /// Assignee check buttons.
  late final _roleTeams = RoleTeams(widget.github)..use(widget.settings.value);

  /// The toolbar's Assigned Issues / Action Required PRs / Created PRs,
  /// across every repo; reloaded after each refresh.
  late final _work = MyWork(widget.github, widget.store);
  bool _wasRefreshing = false;

  /// Errors show in the toolbar pill; never reported as unhandled even if
  /// a newer check replaces this one before it's shown.
  Future<GitHubUser> _loadAccount() => loadAccount(widget.github)..ignore();
  final _collapsed = <String>{};

  /// Runs while gh is missing or signed out; refreshes once gh can read the
  /// signed-in account again, so nobody has to come back and press Refresh.
  Timer? _signInCheck;

  @override
  void initState() {
    super.initState();
    widget.monitor.addListener(_watchSignIn);
    widget.monitor.addListener(_followRefresh);
    _watchSignIn();
    _loadWork();
    _work.addListener(_syncMenuBar);
    widget.settings.addListener(_syncMenuBar);
    // The menu's Projects follow the cards' totals.
    widget.monitor.addListener(_syncMenuBar);
    _statusFilter.addListener(_syncMenuBar);
    _roleTeams.addListener(_syncMenuBar);
    _work.addListener(_syncDockBadge);
    widget.settings.addListener(_syncDockBadge);
    widget.monitor.addListener(_followUnassigned);
    _seenUnassigned
      ..addListener(_syncDockBadge)
      ..load();
    onMenuBarOpen(_openWorkNamed);
    _syncMenuBar();
    _syncDockBadge();
    _work.onNew = _notifyWork;
    _work.onMentions = _notifyMentions;
    widget.monitor.onNewUnassigned = _notifyNewIssues;
    onNotificationOpen(_openNotification);
    onMenuBarCheckUpdates(_checkForUpdates);
    onMenuBarAlwaysOnTop(_toggleAlwaysOnTop);
    _updateCheck = Timer(
      widget.updateCheckDelay,
      _checkForUpdatesAutomatically,
    );
    _lifecycle; // starts listening
    widget.settings.addListener(_useRoleTeams);
  }

  /// Setting → Teams changed: load the changed roles' members.
  void _useRoleTeams() => _roleTeams.use(widget.settings.value);

  @override
  void dispose() {
    widget.monitor.removeListener(_watchSignIn);
    widget.monitor.removeListener(_followRefresh);
    widget.settings.removeListener(_syncMenuBar);
    widget.monitor.removeListener(_syncMenuBar);
    widget.settings.removeListener(_syncDockBadge);
    widget.monitor.removeListener(_followUnassigned);
    _seenUnassigned.dispose();
    onMenuBarOpen(null);
    onNotificationOpen(null);
    onMenuBarCheckUpdates(null);
    onMenuBarAlwaysOnTop(null);
    _updateCheck?.cancel();
    widget.monitor.onNewUnassigned = null;
    _lifecycle.dispose();
    updateMenuBar(const []);
    setDockBadge(0);
    _work.dispose();
    widget.settings.removeListener(_useRoleTeams);
    _signInCheck?.cancel();
    _statusFilter.dispose();
    _roleTeams.dispose();
    super.dispose();
  }

  /// A refresh just finished: reload the work counters too.
  void _followRefresh() {
    final refreshing = widget.monitor.refreshing;
    if (_wasRefreshing && !refreshing) _loadWork();
    _wasRefreshing = refreshing;
  }

  /// Reloads the work counters for the signed-in account (if any), and
  /// from then on reloads them whenever its notifications change.
  Future<void> _loadWork() async {
    try {
      final user = await _account;
      if (!mounted) return;
      await _work.refresh(user.login);
      _work.watchNotifications();
    } on Exception {
      return; // signed out or offline: keep what's shown
    }
  }

  /// Opens [kind]'s items on GitHub (top bar or menu bar) and clears its
  /// red dot.
  void _openWork(WorkKind kind) {
    final login = _work.login;
    if (login == null || !mounted) return;
    _work.markSeen(kind);
    _recheckWork = true;
    openGitHubLink(context, widget.github, kind.url(login));
  }

  /// Opens [mention] on GitHub (at its latest comment) and marks it read
  /// there, so it leaves the @ list (and GitHub's inbox).
  void _openMention(Mention mention) {
    if (!mounted) return;
    openGitHubLink(context, widget.github, mention.url);
    final toast = toaster(context);
    _work.markMentionRead(mention).then((read) {
      if (!read) toast("Couldn't mark the mention as read on GitHub");
    });
  }

  void _markAllMentionsRead() {
    if (!mounted) return;
    final toast = toaster(context);
    _work.markAllMentionsRead().then((failed) {
      if (failed > 0) {
        toast("Couldn't mark ${plural(failed, 'mention')} as read on GitHub");
      }
    });
  }

  /// GitHub's notifications, filtered to mentions.
  static final _mentionsUrl = Uri.https('github.com', '/notifications', {
    'query': 'reason:mention',
  });

  /// Set when a counter was opened on GitHub: the user may act there (close
  /// an issue, merge a PR) without GitHub notifying them of their own
  /// change, so the counts reload once they come back to Polaris.
  bool _recheckWork = false;

  late final _lifecycle = AppLifecycleListener(
    onResume: () {
      if (!_recheckWork) return;
      _recheckWork = false;
      _loadWork();
    },
  );

  /// A menu bar menu pick: a work counter's id, `project:[index]` for a
  /// card (opens what its total counts on GitHub), or `projectNew:[index]`
  /// for its red New count (its unassigned issues, like the card's badge),
  /// `mention:[id]` for an @mention (opened and read), or `mentions:all` /
  /// `mentions:read` for the Mentions section's last rows.
  void _openWorkNamed(String name) {
    if (WorkKind.values.asNameMap()[name] case final kind?) _openWork(kind);
    if (name.startsWith('mention:')) {
      final id = name.substring('mention:'.length);
      for (final mention in _work.mentions) {
        if (mention.id == id) _openMention(mention);
      }
      return;
    }
    if (name == 'mentions:all' && mounted) {
      openGitHubLink(context, widget.github, _mentionsUrl);
      return;
    }
    if (name == 'mentions:read') return _markAllMentionsRead();
    if (name.startsWith('projectNew:') && mounted) {
      final index = int.tryParse(name.substring('projectNew:'.length));
      if (index == null || index >= widget.monitor.watches.length) return;
      final watch = widget.monitor.watches[index];
      _markUnassignedSeen(watch.repoKey);
      openGitHubLink(
        context,
        widget.github,
        withLabelQuery(IssueWatch(watch.repository, '').url, watch.labels),
      );
      return;
    }
    if (name.startsWith('project:') && mounted) {
      final index = int.tryParse(name.substring('project:'.length));
      if (index == null || index >= widget.monitor.watches.length) return;
      openGitHubLink(context, widget.github, _cardTotal(index).url);
    }
  }

  /// Card [index]'s header total, as its card shows it (cardTotal).
  ({int? count, Uri url}) _cardTotal(int index) {
    final watch = widget.monitor.watches[index];
    return cardTotal(
      widget.monitor.resultFor(watch).withLabels(watch.labels),
      hiddenStatuses: _statusFilter.hiddenAmong(widget.monitor.statuses),
      labelFilter: watch.labels,
      assignees: switch (widget.settings.value.role) {
        null => null,
        final role => _roleTeams.members(role),
      },
    );
  }

  /// Always on Top from a card's right-click menu or the menu bar item's.
  void _toggleAlwaysOnTop() {
    final settings = widget.settings.value;
    widget.settings.value = settings.copyWith(
      alwaysOnTop: !settings.alwaysOnTop,
    );
  }

  bool _checkingForUpdates = false;

  /// Check for Updates… from the menu bar item's menu: Setting → About's
  /// check and dialogs, over whatever page is open. Once at a time.
  Future<void> _checkForUpdates({bool automatic = false}) async {
    if (_checkingForUpdates || !mounted) return;
    _checkingForUpdates = true;
    try {
      await checkForUpdates(
        context,
        widget.github,
        settings: widget.settings,
        automatic: automatic,
      );
    } finally {
      _checkingForUpdates = false;
    }
  }

  Timer? _updateCheck;

  /// Shortly after launch, then daily, while Setting → About → Auto Update
  /// is on: asks to install a newer release (unless it was skipped); quiet
  /// otherwise.
  Future<void> _checkForUpdatesAutomatically() async {
    _updateCheck = Timer(
      Dashboard.updateCheckInterval,
      _checkForUpdatesAutomatically,
    );
    if (!widget.settings.value.autoUpdate) return;
    await _checkForUpdates(automatic: true);
  }

  /// A personal red dot lit with new items: a notification, if Setting →
  /// Notifications wants one for [work].
  void _notifyWork(WorkKind work, String login, List<SearchItem> items) {
    final kind = NotifyKind.forWork(work);
    if (kind == null || !widget.settings.value.notifies(kind)) return;
    final single = items.length == 1 ? items.single : null;
    postNotification(
      title: switch ((work, single)) {
        (WorkKind.assignedIssues, _?) => 'Issue assigned to you',
        (WorkKind.assignedIssues, null) =>
          '${items.length} issues assigned to you',
        (_, _?) => 'PR needs your action',
        (_, null) => '${items.length} PRs need your action',
      },
      subtitle: single == null
          ? null
          : '${single.repository} #${single.number}',
      body: notificationBody([for (final item in items) item.title]),
      kind: kind.name,
      url: single?.url ?? work.url(login),
    ).ignore();
  }

  /// New @mentions: a notification, if Setting → Notifications wants one.
  void _notifyMentions(String login, List<Mention> mentions) {
    const kind = NotifyKind.mentions;
    if (!widget.settings.value.notifies(kind)) return;
    final single = mentions.length == 1 ? mentions.single : null;
    final author = single?.comment?.author;
    postNotification(
      title: switch (single) {
        null => '${mentions.length} new mentions',
        _ when author != null && author.isNotEmpty => '@$author mentioned you',
        _ => 'You were mentioned',
      },
      subtitle: single == null
          ? null
          : '${single.thread.repository} · ${single.place}',
      body: single == null
          ? notificationBody([for (final m in mentions) m.thread.title])
          : [
              single.thread.title,
              if (single.comment?.body case final body?)
                body.replaceAll(RegExp(r'\s+'), ' ').trim(),
            ].join('\n'),
      kind: kind.name,
      url: single?.url ?? _mentionsUrl,
    ).ignore();
  }

  /// A card's red badge went up: a notification, if Setting →
  /// Notifications wants repo ones.
  void _notifyNewIssues(String repository, List<GitHubIssue> issues) {
    const kind = NotifyKind.newIssues;
    if (!widget.settings.value.notifies(kind)) return;
    final name = IssueWatch(repository).repoName;
    final single = issues.length == 1 ? issues.single : null;
    postNotification(
      title: single == null
          ? '${issues.length} new issues in $name'
          : 'New issue in $name',
      subtitle: single == null ? null : '#${single.number} · unassigned',
      body: notificationBody([for (final issue in issues) issue.title]),
      kind: kind.name,
      // Several: the repo's unassigned issues, like the badge.
      url: single?.urlFor(repository) ?? IssueWatch(repository, '').url,
    ).ignore();
  }

  /// A notification was clicked: open what it's about; a personal one also
  /// clears its counter's red dot, as if opened from the top bar.
  void _openNotification(NotificationTap tap) {
    if (!mounted) return;
    final work = NotifyKind.values.asNameMap()[tap.kind]?.work;
    if (work != null && _work.login != null) {
      _work.markSeen(work);
      _recheckWork = true;
    }
    // One mention: it's read now, like opening it from the @ list.
    if (tap.kind == NotifyKind.mentions.name) {
      for (final mention in _work.mentions) {
        if (mention.url == tap.url) _work.markMentionRead(mention).ignore();
      }
    }
    // New Issues: the URL names the repo (github.com/owner/repo/…).
    if (tap.url?.pathSegments case [
      final owner,
      final name,
      ...,
    ] when tap.kind == NotifyKind.newIssues.name) {
      _markUnassignedSeen('$owner/$name'.toLowerCase());
    }
    if (tap.url case final url?) openGitHubLink(context, widget.github, url);
  }

  /// What the menu bar shows now; sent only when it changes.
  String? _menuBarShown;

  /// Mirrors the work counters into the macOS menu bar (Setting → Menu Bar
  /// picks which show there; its menu lists all three). Simple: only the
  /// picked ones above 0, or Polaris' star when they're all 0. Off: no
  /// menu bar item.
  void _syncMenuBar() {
    final settings = widget.settings.value;
    final mode = settings.menuBarMode;
    final picked = settings.menuBar;
    final inBar = switch (mode) {
      MenuBarMode.off => const <WorkKind>{},
      MenuBarMode.simple => {
        for (final kind in picked)
          if ((_work.count(kind) ?? 0) > 0) kind,
      },
      MenuBarMode.full => picked,
    };
    final allMentions = _work.mentions;
    // Setting → Menu Bar → Mentions: @ N in the bar, like the counters
    // (Simple: only above 0).
    final mentionsInBar =
        settings.menuBarMentions &&
        switch (mode) {
          MenuBarMode.off => false,
          MenuBarMode.simple => allMentions.isNotEmpty,
          MenuBarMode.full => true,
        };
    final star =
        mode == MenuBarMode.simple &&
        (picked.isNotEmpty || settings.menuBarMentions) &&
        inBar.isEmpty &&
        !mentionsInBar;
    final entries = <MenuBarEntry>[
      if (picked.isNotEmpty)
        for (final kind in WorkKind.values)
          (
            id: kind.name,
            title: kind.menuTitle,
            count: _work.count(kind),
            unseen: _work.hasNew(kind),
            inBar: inBar.contains(kind),
            lightColor: WorkCounters.colorOf(kind, Brightness.light).toARGB32(),
            darkColor: WorkCounters.colorOf(kind, Brightness.dark).toARGB32(),
          ),
    ];
    final projects = <MenuBarProject>[
      for (final (index, watch) in widget.monitor.watches.indexed)
        (
          name: watch.repoName,
          tags: [...?watch.labels],
          count: _cardTotal(index).count,
          // The card's red New badge: unassigned, whatever the filters.
          unassigned:
              widget.monitor
                  .resultFor(watch)
                  .withLabels(watch.labels)
                  .snapshot
                  ?.issues
                  .where((issue) => issue.assignees.isEmpty)
                  .length ??
              0,
        ),
    ];
    final account = _work.login;
    final mentions = <MenuBarMention>[
      for (final mention in allMentions.take(10))
        (
          id: mention.id,
          title: mention.thread.title,
          detail: [
            mention.place,
            if (mention.comment?.author case final author?
                when author.isNotEmpty)
              '@$author',
          ].join(' · '),
        ),
    ];
    final shown =
        '$account $entries $projects ${settings.menuBarSpacing} $star '
        '$mentions ${allMentions.length} $mentionsInBar';
    if (shown == _menuBarShown) return;
    _menuBarShown = shown;
    updateMenuBar(
      entries,
      spacing: settings.menuBarSpacing,
      star: star,
      projects: projects,
      account: account,
      mentions: mentions,
      mentionCount: allMentions.length,
      mentionsInBar: mentionsInBar,
      mentionLightColor: WorkCounters.mentionColor(Brightness.light).toARGB32(),
      mentionDarkColor: WorkCounters.mentionColor(Brightness.dark).toARGB32(),
    );
  }

  /// Watched repos' unassigned issues already seen (Setting → Badge → New
  /// Issues).
  late final _seenUnassigned = SeenUnassigned(widget.store);

  /// Cards (re)loaded: a repo's first load sets what's seen; the badge
  /// follows.
  void _followUnassigned() {
    _seenUnassigned.baseline(widget.monitor.repositories);
    _syncDockBadge();
  }

  /// A card's red badge or a New Issues notification: [repoKey]'s
  /// unassigned issues were looked at.
  void _markUnassignedSeen(String repoKey) {
    for (final repo in widget.monitor.repositories) {
      if (repo.watch.repoKey == repoKey) _seenUnassigned.markSeen(repo);
    }
  }

  /// What the Dock badge shows now; sent only when it changes.
  int? _dockBadgeShown;

  /// The Dock icon's red number: new items not seen yet, of the kinds
  /// Setting → Notifications picks; gone at 0.
  void _syncDockBadge() {
    var count = 0;
    for (final kind in widget.settings.value.badge) {
      count += switch (kind) {
        NotifyKind.mentions => _work.mentions.length,
        NotifyKind.newIssues => _seenUnassigned.unseen(
          widget.monitor.repositories,
        ),
        _ => _work.unseen(kind.work!),
      };
    }
    if (count == _dockBadgeShown) return;
    _dockBadgeShown = count;
    setDockBadge(count);
  }

  void _watchSignIn() {
    final waiting = widget.monitor.repositories.any(
      (repo) => repo.failure?.needsSignIn ?? false,
    );
    if (!waiting) {
      // Signed in again some other way (e.g. Refresh): show the account.
      if (_signInCheck != null) _account = _loadAccount();
      _signInCheck?.cancel();
      _signInCheck = null;
      return;
    }
    if (_signInCheck != null) return;
    // Just signed out (or gh went missing): the toolbar says so.
    _account = _loadAccount();
    _signInCheck = Timer.periodic(widget.signInCheckInterval, (_) async {
      if (widget.monitor.refreshing) return;
      try {
        final account = _loadAccount();
        await account;
        _account = account;
      } on Exception {
        return; // still signed out
      }
      _signInCheck?.cancel();
      _signInCheck = null;
      if (mounted) unawaited(widget.monitor.refresh());
    });
  }

  void _showHelp(GitHubFailure failure) => showGitHubHelp(
    context,
    failure: failure,
    github: widget.github,
    onCheckAgain: _checkAgain,
  );

  /// After following the sign-in help: recheck the account and reload.
  void _checkAgain() {
    setState(() => _account = _loadAccount());
    widget.monitor.refresh();
  }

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

  /// Open issues assigned to someone in [role] (null = everyone) that the
  /// cards can show: within each repo's watched tags, not of a hidden
  /// status. Null until any repo has loaded, or while [role]'s teams
  /// aren't known.
  int? _roleCount(TeamRole? role, Set<String> hiddenStatuses) {
    final members = role == null ? null : _roleTeams.members(role);
    if (role != null && members == null) return null;
    final filters = _labelFilters;
    int? total;
    for (final repo in widget.monitor.repositories) {
      final snapshot = repo.snapshot;
      if (snapshot == null) continue;
      final labels = filters[repo.watch.repoKey];
      final issues = labels == null
          ? snapshot.issues
          : snapshot.withLabels(labels).issues;
      total =
          (total ?? 0) +
          issues
              .where(
                (issue) =>
                    !hiddenStatuses.contains(issue.status ?? '') &&
                    (members == null ||
                        issue.assignees.any(
                          (name) => members.contains(name.toLowerCase()),
                        )),
              )
              .length;
    }
    return total;
  }

  /// Adds a card on the repo of card [index] for [labels], right below it.
  Future<String?> _addWatch(int index, Set<String>? labels) async {
    final current = widget.monitor.watches;
    if (index < 0 || index >= current.length) {
      return 'That card no longer exists.';
    }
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

  /// A card's watch after its tags were changed (see [_indexOf]).
  final _replacedBy = Expando<IssueWatch>('replacedBy');

  /// Where [watch]'s card is now (-1 if gone). An open tag list keeps
  /// working on its own card even after other cards were removed (✓ Card)
  /// and the positions shifted.
  int _indexOf(IssueWatch watch) {
    var current = watch;
    for (var next = _replacedBy[current]; next != null;) {
      current = next;
      next = _replacedBy[current];
    }
    return widget.monitor.watches.indexWhere(
      (other) => identical(other, current),
    );
  }

  /// ✓ Card on card [index]'s tag list: removes the repo's other cards
  /// watching just [label] (never card [index] itself).
  Future<String?> _removeTagWatches(int index, String label) async {
    final current = widget.monitor.watches;
    if (index < 0 || index >= current.length) {
      return 'That card no longer exists.';
    }
    final repoKey = current[index].repoKey;
    final watches = [
      for (final (i, watch) in current.indexed)
        if (i == index ||
            watch.repoKey != repoKey ||
            watch.labels?.length != 1 ||
            watch.labels!.single != label)
          watch,
    ];
    if (watches.length == current.length) return null;
    widget.monitor.replaceWatches(watches);
    try {
      await widget.store.save(watches);
      return null;
    } on Exception {
      return 'Unable to remove the card.';
    }
  }

  /// Saves new tags for card [index] (from its tag list).
  void _setLabels(int index, Set<String>? labels) {
    final current = widget.monitor.watches;
    if (index < 0 || index >= current.length) return;
    final replacement = IssueWatch.tagged(current[index].repository, labels);
    _replacedBy[current[index]] = replacement;
    final watches = List.of(current)..[index] = replacement;
    _save(watches, 'Unable to save the card\'s labels.');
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

  /// Sirius-style card context menu (native macOS menu): Clone, Layout ›,
  /// Remove.
  /// Each card's RepaintBoundary, for Copy as Image.
  final _shotKeys = <String, GlobalKey>{};

  /// Right-click → Copy as Image: renders the card at the screen's resolution
  /// and puts the PNG on the clipboard.
  Future<void> _copyCardImage(String cardKey) async {
    final toast = toaster(context);
    final boundary =
        _shotKeys[cardKey]?.currentContext?.findRenderObject()
            as RenderRepaintBoundary?;
    if (boundary == null) return;
    final image = await boundary.toImage(
      pixelRatio: View.of(context).devicePixelRatio,
    );
    final png = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    final copied =
        png != null && await copyImageToClipboard(png.buffer.asUint8List());
    toast(copied ? 'Card copied to the clipboard' : "Couldn't copy the card");
  }

  /// [label]: a label bar was right-clicked; Add Card for it comes first,
  /// unless the repo already has a card for just that label.
  void _showCardMenu(int index, String cardKey, {String? label}) {
    final watch = widget.monitor.watches[index];
    final settings = widget.settings.value;
    final labelCarded =
        label != null &&
        widget.monitor.watches.any(
          (other) =>
              other.repoKey == watch.repoKey &&
              other.labels?.length == 1 &&
              other.labels!.single == label,
        );
    widget.contextMenu.show([
      if (label != null && !labelCarded) ...[
        ContextMenuItem(
          'Add Card for "$label"',
          onSelected: () => _addWatch(index, {label}),
        ),
        null,
      ],
      // Same repo and tags, right below this card.
      ContextMenuItem(
        'Clone',
        onSelected: () => _addWatch(index, watch.labels),
      ),
      // This card as an image on the clipboard, to paste anywhere.
      ContextMenuItem(
        'Copy as Image',
        onSelected: () => _copyCardImage(cardKey),
      ),
      null,
      ContextMenuItem(
        'Layout',
        submenu: [
          for (final MapEntry(key: name, value: height)
              in ViewSettings.layouts.entries)
            ContextMenuItem(
              name,
              checked: settings.cardHeight == height,
              onSelected: () => widget.settings.value = widget.settings.value
                  .copyWith(cardHeight: height),
            ),
        ],
      ),
      ContextMenuItem(
        'Always on Top',
        checked: settings.alwaysOnTop,
        onSelected: _toggleAlwaysOnTop,
      ),
      null,
      ContextMenuItem('Remove', onSelected: () => _removeWatch(index)),
    ]);
  }

  /// A card's labels by person as a local HTML page, opened in the
  /// browser: its issues (its labels and statuses applied) for every team,
  /// people grouped RD, PM, QA; each count opens the same issues on GitHub.
  Future<void> _openLabelTable(
    IssueWatch watch,
    WatchedIssues repo,
    Set<String> hiddenStatuses,
  ) async {
    final toast = toaster(context);
    final labelFilter = watch.labels;
    final issues = repo.withLabels(labelFilter).snapshot?.issues ?? const [];
    final hidden = hiddenStatuses.intersection({
      for (final issue in issues) issue.status ?? '',
    });
    final title = '${watch.repoName} · Open Issues';
    // What's counted, under the title.
    final subtitle = [
      'By label and assignee',
      watch.labelsLabel,
      if (hidden.isNotEmpty)
        'Hiding ${[for (final status in hidden) status.statusLabel].join(', ')}',
    ].join(' · ');
    // The page starts in the app's look (Setting → Theme, as shown now).
    final dark = Theme.of(context).brightness == Brightness.dark;
    final table = LabelTable.build(
      title: title,
      subtitle: subtitle,
      issues: [
        for (final issue in issues)
          if (!hidden.contains(issue.status ?? '')) issue,
      ],
      teams: {
        for (final role in TeamRole.values) role: _roleTeams.members(role),
      },
      urlFor: ({login, label, without}) {
        final url = IssueWatch(
          watch.repository,
          login,
        ).urlWithoutStatuses(hidden);
        final terms = [
          url.queryParameters['q'] ?? '',
          if (label != null) 'label:${jsonEncode(label)}',
          // No label: none of the table's feature labels.
          for (final name in (without ?? const <String>{}).toList()..sort())
            '-label:${jsonEncode(name)}',
        ];
        return withLabelQuery(
          url.replace(
            queryParameters: {...url.queryParameters, 'q': terms.join(' ')},
          ),
          labelFilter,
        );
      },
    );
    if (!await _openPage([
      watch.repository,
      ...?watch.labels?.toList()?..sort(),
      'labels',
    ], table.toHtml(dark: dark))) {
      toast("Couldn't open the table");
    }
  }

  /// Writes [html] to a local page named after [name] (rewritten each time:
  /// always the latest) and opens it in the browser; false if it couldn't.
  Future<bool> _openPage(List<String> name, String html) async {
    try {
      // Small, and written at once (widget tests run in fake time, where
      // async file I/O never finishes).
      final directory = Directory('${Directory.systemTemp.path}/polaris')
        ..createSync(recursive: true);
      final file = File(
        '${directory.path}/'
        '${name.join('-').replaceAll(RegExp(r'[^A-Za-z0-9_.-]+'), '_')}.html',
      )..writeAsStringSync(html);
      return await widget.github.openInBrowser(file.uri);
    } on Exception {
      return false;
    }
  }

  /// [watches]' open issues as a page in the browser, filtered there
  /// (issue_list_html.dart): each repo's card labels ([labelFilters])
  /// applied; the Status row starts without [hiddenStatuses] and, with
  /// [assignees] (the toolbar role's logins), People on its people.
  Future<void> _openIssueList(
    List<IssueWatch> watches, {
    Set<String> hiddenStatuses = const {},
    Map<String, Set<String>> labelFilters = const {},
    Set<String>? assignees,
  }) async {
    final toast = toaster(context);
    final sections = [
      for (final watch in watches)
        (
          watch: watch,
          issues:
              widget.monitor
                  .resultFor(watch)
                  .withLabels(labelFilters[watch.repoKey])
                  .snapshot
                  ?.issues ??
              const <GitHubIssue>[],
          cardLabels: labelFilters[watch.repoKey],
        ),
    ];
    final watch = watches.first;
    final title = switch ((watches.length, watch.assignee)) {
      (> 1, _) => 'Open Issues',
      (_, null) => '${watch.repoName} · Open Issues',
      (_, '') => '${watch.repoName} · New',
      (_, final login?) => '${watch.repoName} · $login',
    };
    final html = issueListHtml(
      title: title,
      sections: sections,
      hiddenStatuses: hiddenStatuses,
      // The role's people on these issues, like the card's bars.
      people: switch (assignees) {
        null => null,
        final who => {
          for (final section in sections)
            for (final issue in section.issues)
              for (final login in issue.assignees)
                if (who.contains(login.toLowerCase())) login,
        },
      },
      dark: Theme.of(context).brightness == Brightness.dark,
    );
    final name = watches.length > 1
        ? ['all', 'issues']
        : [
            watch.repository,
            ...?labelFilters[watch.repoKey]?.toList()?..sort(),
            watch.assignee ?? '',
            'issues',
          ];
    if (!await _openPage(name, html)) toast("Couldn't open the issue list");
  }

  /// One watch card.
  Widget _buildCard(
    BuildContext context,
    int index, {
    required List<String> cardKeys,
    required Set<String> hiddenStatuses,
  }) {
    final watch = widget.monitor.watches[index];
    final repoKey = watch.repoKey;
    final cardKey = cardKeys[index];
    final labelFilter = watch.labels;
    final repoResult = widget.monitor.resultFor(watch);
    final repoIssues = repoResult.snapshot?.issues ?? const <GitHubIssue>[];
    // The toolbar's role (null = All, or its teams not readable).
    final roleMembers = switch (widget.settings.value.role) {
      null => null,
      final role => _roleTeams.members(role),
    };
    return GestureDetector(
      key: ValueKey(cardKey),
      onSecondaryTap: () => _showCardMenu(index, cardKey),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        // What Copy as Image captures.
        child: RepaintBoundary(
          key: _shotKeys.putIfAbsent(cardKey, GlobalKey.new),
          child: IssueCard(
            reorderIndex: index,
            cardHeight: widget.settings.value.cardHeight,
            showCounts: widget.settings.value.showCounts,
            groupByLabel: widget.settings.value.groupByLabel,
            footerStatuses: widget.settings.value.role?.footerStatuses,
            onOpenLabelTable: () =>
                _openLabelTable(watch, repoResult, hiddenStatuses),
            onLabelMenu: (label) =>
                _showCardMenu(_indexOf(watch), cardKey, label: label),
            repo: repoResult.withLabels(labelFilter),
            allIssues: repoIssues,
            labelFilter: labelFilter,
            // Found again at call time: the tag list may stay open while
            // ✓ Card removes other cards and shifts this one.
            onLabelFilter: (labels) => _setLabels(_indexOf(watch), labels),
            onAddWatch: (labels) => _addWatch(_indexOf(watch), labels),
            onRemoveWatch: (label) => _removeTagWatches(_indexOf(watch), label),
            // Other cards with just one tag; this card itself doesn't count,
            // so its ✓ never removes the card whose list is open.
            cardedTags: {
              for (final (i, other) in widget.monitor.watches.indexed)
                if (i != index &&
                    other.repoKey == repoKey &&
                    other.labels?.length == 1)
                  other.labels!.single,
            },
            watches: [watch],
            hiddenStatuses: hiddenStatuses,
            collapsed: _collapsed.contains(cardKey),
            onOpenGitHub: (url) => openGitHubLink(context, widget.github, url),
            onCollapse: () => setState(() {
              if (!_collapsed.remove(cardKey)) {
                _collapsed.add(cardKey);
              }
            }),
            qaMembers: _roleTeams.members(TeamRole.qa),
            rdMembers: _roleTeams.members(TeamRole.rd),
            assignees: roleMembers,
            onOpenNewIssues: () => _markUnassignedSeen(repoKey),
            onCheckAssignees: () => Navigator.of(context).push<void>(
              MaterialPageRoute<void>(
                builder: (_) => AssigneeCheckPage(
                  monitor: widget.monitor,
                  github: widget.github,
                  roleTeams: _roleTeams,
                  watch: watch,
                ),
              ),
            ),
            onOpenGroup: (watch, hidden) => _openIssueList(
              [watch],
              hiddenStatuses: hidden,
              labelFilters: {repoKey: ?labelFilter},
              // The card's role carries over, except into the unassigned
              // list (nobody's role).
              assignees: watch.assignee == null ? roleMembers : null,
            ),
          ),
        ),
      ),
    );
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
        builder: (_) => SettingsPage(
          settings: widget.settings,
          monitor: widget.monitor,
          statusFilter: _statusFilter,
          github: widget.github,
        ),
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
          listenable: Listenable.merge([
            monitor,
            widget.settings,
            _statusFilter,
            _roleTeams,
          ]),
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
            final statuses = monitor.statuses;
            final hiddenStatuses = _statusFilter.hiddenAmong(statuses);
            final total = monitor.countFor();
            final failures = repositories
                .where((repo) => repo.error != null)
                .toList();
            final lastRefresh = monitor.lastCompleteRefresh;
            final intervalLabel = switch (monitor.interval) {
              null => 'Auto-refresh off',
              final interval => 'Every ${interval.inMinutes} min',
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
                    // Fixed height: nothing in the bar may make it grow.
                    child: Container(
                      height: _toolbarHeight,
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      child: Row(
                        children: [
                          Expanded(
                            // The account gets the rest of the width, so the
                            // buttons hug the right.
                            child: Align(
                              alignment: Alignment.centerLeft,
                              child: AccountChip(
                                github: widget.github,
                                account: _account,
                                onCheckAgain: _checkAgain,
                                onOpenProfile: (login) => openGitHubLink(
                                  context,
                                  widget.github,
                                  Uri.https('github.com', '/$login'),
                                ),
                                // Setting → Menu Bar picks which show here
                                // too (the menu bar's menu lists all).
                                trailing: (login) => ListenableBuilder(
                                  listenable: widget.settings,
                                  builder: (context, _) => WorkCounters(
                                    work: _work,
                                    shown: widget.settings.value.menuBar,
                                    showMentions:
                                        widget.settings.value.menuBarMentions,
                                    onOpen: _openWork,
                                    onOpenMention: _openMention,
                                    onMarkAllMentionsRead: _markAllMentionsRead,
                                    onOpenAllMentions: () => openGitHubLink(
                                      context,
                                      widget.github,
                                      _mentionsUrl,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 6),
                          // The cards' bars: by assignee or label, right
                          // next to the role.
                          _GroupByButton(settings: widget.settings),
                          const SizedBox(width: 6),
                          // Whose issues the cards count: RD / QA / PM / All
                          // (Setting → Teams). The account keeps the rest of
                          // the width.
                          ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 120),
                            child: RoleFilterButton(
                              settings: widget.settings,
                              roleTeams: _roleTeams,
                              countFor: (role) =>
                                  _roleCount(role, hiddenStatuses),
                            ),
                          ),
                          const SizedBox(width: 8),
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
                            itemBuilder: (context, index) => _buildCard(
                              context,
                              index,
                              cardKeys: cardKeys,
                              hiddenStatuses: hiddenStatuses,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (failures.isNotEmpty)
                    _RefreshWarning(failures: failures, onHelp: _showHelp),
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
                                        // The footer counts every status.
                                        : () => _openIssueList(
                                            [
                                              for (final repo in repoList)
                                                repo.watch,
                                            ],
                                            labelFilters: {..._labelFilters},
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
                              CustomPaint(
                                size: const Size.square(22),
                                painter: _FolderPlusPainter(onFooter),
                              ),
                              'Watches',
                              _openWatches,
                            ),
                            (
                              Icon(Icons.settings, size: 22, color: onFooter),
                              'Settings',
                              _openSettings,
                            ),
                          ]) ...[
                            const SizedBox(width: 12),
                            Tooltip(
                              message: tip,
                              child: InkResponse(
                                onTap: onTap,
                                radius: 18,
                                child: Padding(
                                  padding: const EdgeInsets.all(2),
                                  child: icon,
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

/// The toolbar's bar toggle: each card's bars per assignee (👤) or per
/// label (🏷); a click switches.
class _GroupByButton extends StatelessWidget {
  const _GroupByButton({required this.settings});

  final ValueNotifier<ViewSettings> settings;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final byLabel = settings.value.groupByLabel;
    return Tooltip(
      message: byLabel
          ? 'Bars by label · click for bars by assignee'
          : 'Bars by assignee · click for bars by label',
      child: InkWell(
        key: const ValueKey('toolbar-group-by'),
        customBorder: const StadiumBorder(),
        onTap: () =>
            settings.value = settings.value.copyWith(groupByLabel: !byLabel),
        child: Ink(
          decoration: ShapeDecoration(
            shape: StadiumBorder(
              side: BorderSide(color: scheme.outlineVariant),
            ),
          ),
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
          child: Icon(
            byLabel ? Icons.sell_outlined : Icons.person_outline,
            size: 16,
          ),
        ),
      ),
    );
  }
}

class _RefreshWarning extends StatelessWidget {
  const _RefreshWarning({required this.failures, required this.onHelp});

  final List<WatchedIssues> failures;

  /// Opens step-by-step help for the most serious failure.
  final ValueChanged<GitHubFailure> onHelp;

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
    // Tap the strip for step-by-step help instead of a hover tooltip.
    return Material(
      color: account ? _accountBackground : _networkBackground,
      child: InkWell(
        key: const ValueKey('refresh-warning'),
        onTap: () => onHelp(issues.first),
        child: Padding(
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
              const SizedBox(width: 6),
              Text(
                'Help',
                style: TextStyle(
                  color: foreground,
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                  decoration: TextDecoration.underline,
                  decorationColor: foreground,
                ),
              ),
              Icon(Icons.chevron_right, color: foreground, size: 14),
            ],
          ),
        ),
      ),
    );
  }
}

/// Lucide's "folder-plus" icon (ISC license), drawn from its 24 × 24 paths:
/// a folder outline with a "+" inside.
class _FolderPlusPainter extends CustomPainter {
  const _FolderPlusPainter(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / 24, size.height / 24);
    final stroke = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    // M20 20a2 2 0 0 0 2-2V8a2 2 0 0 0-2-2h-7.9a2 2 0 0 1-1.69-.9
    // L9.6 3.9A2 2 0 0 0 7.93 3H4a2 2 0 0 0-2 2v13a2 2 0 0 0 2 2Z
    const corner = Radius.circular(2);
    final folder = Path()
      ..moveTo(20, 20)
      ..arcToPoint(const Offset(22, 18), radius: corner, clockwise: false)
      ..lineTo(22, 8)
      ..arcToPoint(const Offset(20, 6), radius: corner, clockwise: false)
      ..lineTo(12.1, 6)
      ..arcToPoint(const Offset(10.41, 5.1), radius: corner)
      ..lineTo(9.6, 3.9)
      ..arcToPoint(const Offset(7.93, 3), radius: corner, clockwise: false)
      ..lineTo(4, 3)
      ..arcToPoint(const Offset(2, 5), radius: corner, clockwise: false)
      ..lineTo(2, 18)
      ..arcToPoint(const Offset(4, 20), radius: corner, clockwise: false)
      ..close();
    canvas
      ..drawPath(folder, stroke)
      // M12 10v6 / M9 13h6
      ..drawLine(const Offset(12, 10), const Offset(12, 16), stroke)
      ..drawLine(const Offset(9, 13), const Offset(15, 13), stroke);
  }

  @override
  bool shouldRepaint(_FolderPlusPainter oldDelegate) =>
      oldDelegate.color != color;
}
