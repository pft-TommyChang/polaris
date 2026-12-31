import 'dart:async';

import 'package:flutter/foundation.dart';

import 'github_issues.dart';
import 'watch_store.dart';
import 'work_kind.dart';

export 'work_kind.dart';

/// An unread @mention in my GitHub notifications (one thread: an issue or
/// PR), with its latest comment once read.
class Mention {
  Mention(this.thread, [this.comment]);

  final GitHubNotification thread;

  /// Who wrote the thread's latest comment and what it says; null until
  /// loaded (or when it can't be).
  GitHubComment? comment;

  String get id => thread.id;

  /// An @org/team I'm in, rather than me.
  bool get isTeam => thread.reason == 'team_mention';

  /// Straight to the comment when known, else the issue or PR.
  Uri get url => comment?.url ?? thread.url;

  /// "repo #12" (the repo's name without its owner).
  String get place {
    final name = thread.repository.split('/').last;
    final number = thread.url.pathSegments.length == 4
        ? ' #${thread.url.pathSegments.last}'
        : '';
    return '$name$number';
  }

  /// Whether the latest activity @mentions [login] itself. GitHub keeps
  /// a thread's reason `mention` for every later comment too; only these
  /// are worth a notification. Unknown (comment not loaded) counts.
  bool mentions(String login) {
    final body = comment?.body;
    if (body == null || isTeam) return true;
    return RegExp(
      '@${RegExp.escape(login)}(?![\\w-])',
      caseSensitive: false,
    ).hasMatch(body);
  }

  String get _key => '$id@${thread.updatedAt.toIso8601String()}';
}

/// Counts for each [WorkKind] and which of them have new items. Items gone
/// since (closed, merged, unassigned) never light the dot.
class MyWork extends ChangeNotifier {
  MyWork(this.github, this.store);

  final GitHubIssues github;
  final WatchStore store;

  /// Runs when a reload lights [kind]'s red dot with items that weren't
  /// there on the previous load (a macOS notification). Not on the first
  /// load after launch or a change of account: those only set the baseline.
  void Function(WorkKind kind, String login, List<SearchItem> items)? onNew;

  /// Runs when new @mentions arrive (a macOS notification); not for those
  /// already unread at launch or a change of account.
  void Function(String login, List<Mention> mentions)? onMentions;

  /// Unread @mentions, newest first (team ones only with [teamMentions]).
  List<Mention> get mentions => [
    for (final mention in _mentions)
      if (teamMentions || !mention.isTeam) mention,
  ];
  var _mentions = <Mention>[];

  /// Whether the notifications have been read for the current account
  /// (until then the @ counter shows –).
  bool get mentionsLoaded => _mentionsLoaded;
  bool _mentionsLoaded = false;

  /// Setting → Notifications → Team Mentions.
  bool get teamMentions => _teamMentions;
  bool _teamMentions = false;
  set teamMentions(bool on) {
    if (on == _teamMentions) return;
    _teamMentions = on;
    _notify();
  }

  /// Latest comments already read, by thread and its update time.
  final _comments = <String, GitHubComment>{};

  /// Mentions [onMentions] already reported (thread and update time).
  final _reportedMentions = <String>{};

  /// Threads marked read here, by update time: hidden even if a check
  /// started before still lists them.
  final _dismissed = <String, DateTime>{};

  /// Ids [onNew] already reported, so one that leaves and comes back (or
  /// a flaky search) doesn't notify twice.
  final _reported = <String>{};

  String? _login;
  final _results = <WorkKind, SearchResult>{};

  /// Items already seen per "login:kind"; loaded once.
  Map<String, Set<String>>? _seen;
  int _generation = 0;
  bool _disposed = false;

  /// Notifications check (see [watchNotifications]): its next run, and the
  /// tag of the last answer.
  Timer? _watch;
  String? _etag;

  /// The account the counts are for; null until one has loaded.
  String? get login => _login;

  /// Null until loaded for the current account.
  int? count(WorkKind kind) => _results[kind]?.count;

  bool hasNew(WorkKind kind) => unseen(kind) > 0;

  /// How many of [kind]'s items light its red dot (not seen yet); 0 for
  /// kinds without one.
  int unseen(WorkKind kind) {
    final result = _results[kind];
    final seen = _seen?[_seenKey(kind)];
    if (!kind.notifies || result == null || seen == null) return 0;
    return result.ids.where((id) => !seen.contains(id)).length;
  }

  String _seenKey(WorkKind kind) => '${_login?.toLowerCase()}:${kind.name}';

  /// Reloads every count for [login]; a failed search keeps its last count.
  Future<void> refresh(String login) async {
    if (login != _login) {
      _login = login;
      _etag = null;
      _results.clear();
      _reported.clear();
      _mentions = [];
      _mentionsLoaded = false;
      _dismissed.clear();
      _notify();
    }
    final generation = ++_generation;
    _seen ??= await store.loadSeenWork();
    await Future.wait([
      for (final kind in WorkKind.values)
        github
            .searchAll(kind.queries(login))
            .then((result) {
              if (generation != _generation) return;
              final previous = _results[kind];
              _results[kind] = result;
              _reportNew(kind, login, previous, result);
              // First look at this kind: everything open now counts as seen.
              if (kind.notifies && !_seen!.containsKey(_seenKey(kind))) {
                _seen![_seenKey(kind)] = result.ids;
                _saveSeen();
              }
              _notify();
            })
            .catchError((Object _) {}),
    ]);
  }

  /// Checks the account's GitHub notifications now and then every minute
  /// (or as GitHub asks), like Gitify; when they change (assigned, review
  /// requested, a PR merged…) the counts reload at once instead of waiting
  /// for the next refresh. Unchanged checks don't use the rate limit. Only
  /// these counts reload, never the cards.
  void watchNotifications() {
    if (_watch == null) unawaited(_checkNotifications());
  }

  Future<void> _checkNotifications() async {
    _watch = Timer(const Duration(days: 1), () {}); // running
    var wait = const Duration(minutes: 1);
    final login = _login;
    if (login != null) {
      try {
        final first = _etag == null;
        final check = await github.notificationsChanged(_etag);
        if (_disposed || login != _login) return;
        _etag = check.etag;
        wait = check.wait;
        if (check.unread case final unread?) {
          await _updateMentions(login, unread, report: !first);
        }
        // The first answer only sets the baseline.
        if (check.changed && !first) await refresh(login);
      } on Exception {
        // Offline or signed out: try again next time.
      }
    }
    if (_disposed) return;
    _watch?.cancel();
    _watch = Timer(wait, _checkNotifications);
  }

  void _reportNew(
    WorkKind kind,
    String login,
    SearchResult? previous,
    SearchResult result,
  ) {
    final seen = _seen?[_seenKey(kind)];
    final onNew = this.onNew;
    if (!kind.notifies || previous == null || seen == null || onNew == null) {
      return;
    }
    final fresh = [
      for (final id in result.ids)
        if (!previous.ids.contains(id) &&
            !seen.contains(id) &&
            _reported.add(id))
          ?result.items[id],
    ];
    if (fresh.isNotEmpty) onNew(kind, login, fresh);
  }

  /// The unread threads now: keeps the mentions, reads new ones' latest
  /// comments, and reports those that @mention me ([report]: not the
  /// first look).
  Future<void> _updateMentions(
    String login,
    List<GitHubNotification> unread, {
    required bool report,
  }) async {
    final before = {for (final mention in _mentions) mention._key};
    final next = [
      for (final thread in unread)
        if ((thread.reason == 'mention' || thread.reason == 'team_mention') &&
            _dismissed[thread.id] != thread.updatedAt)
          Mention(thread),
    ]..sort((a, b) => b.thread.updatedAt.compareTo(a.thread.updatedAt));
    for (final mention in next) {
      mention.comment = _comments[mention._key];
    }
    _mentions = next;
    _mentionsLoaded = true;
    _notify();

    // A handful at a time is plenty; the rest show without a preview.
    await Future.wait([
      for (final mention in next.take(20))
        if (mention.comment == null && mention.thread.latestComment != null)
          github
              .comment(mention.thread.latestComment!)
              .then((comment) {
                _comments[mention._key] = comment;
                mention.comment = comment;
              })
              .catchError((Object _) {}),
    ]);
    if (_disposed || login != _login) return;
    _notify();

    final onMentions = this.onMentions;
    if (!report || onMentions == null) return;
    final fresh = [
      for (final mention in mentions)
        if (!before.contains(mention._key) &&
            mention.mentions(login) &&
            _reportedMentions.add(mention._key))
          mention,
    ];
    if (fresh.isNotEmpty) onMentions(login, fresh);
  }

  /// Opened [mention]: it's read on GitHub and leaves the list at once.
  /// False (and it's back) when GitHub refused.
  Future<bool> markMentionRead(Mention mention) =>
      _markRead([mention]).then((failed) => failed.isEmpty);

  /// Marks every mention shown as read; how many GitHub refused.
  Future<int> markAllMentionsRead() =>
      _markRead(mentions).then((failed) => failed.length);

  Future<List<Mention>> _markRead(List<Mention> marked) async {
    if (marked.isEmpty) return const [];
    for (final mention in marked) {
      _dismissed[mention.id] = mention.thread.updatedAt;
    }
    final ids = {for (final mention in marked) mention.id};
    _mentions = [
      for (final mention in _mentions)
        if (!ids.contains(mention.id)) mention,
    ];
    _notify();
    final failed = <Mention>[];
    await Future.wait([
      for (final mention in marked)
        github.markThreadRead(mention.id).catchError((Object _) {
          failed.add(mention);
        }),
    ]);
    if (failed.isNotEmpty && !_disposed) {
      for (final mention in failed) {
        _dismissed.remove(mention.id);
      }
      _mentions = [..._mentions, ...failed]
        ..sort((a, b) => b.thread.updatedAt.compareTo(a.thread.updatedAt));
      _notify();
    }
    return failed;
  }

  /// The user looked at [kind]'s items: its dot goes out.
  void markSeen(WorkKind kind) {
    final result = _results[kind];
    final seen = _seen;
    if (!kind.notifies || result == null || seen == null) return;
    seen[_seenKey(kind)] = result.ids;
    _saveSeen();
    _notify();
  }

  void _saveSeen() => store.saveSeenWork(_seen!).ignore();

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _watch?.cancel();
    super.dispose();
  }
}
