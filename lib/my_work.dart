import 'dart:async';

import 'package:flutter/foundation.dart';

import 'github_issues.dart';
import 'watch_store.dart';
import 'work_kind.dart';

export 'work_kind.dart';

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
