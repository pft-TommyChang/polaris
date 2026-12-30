import 'package:flutter/foundation.dart';

import 'github_issues.dart';
import 'watch_store.dart';

/// The toolbar's three counters next to the account, across every repo the
/// account can see (not only the watched ones).
enum WorkKind {
  /// Open issues assigned to me.
  assignedIssues('Assigned Issues', notifies: true),

  /// Open PRs assigned to me or waiting for my review.
  actionPrs('Action Required PRs', notifies: true),

  /// Open PRs I opened.
  createdPrs('Created PRs');

  const WorkKind(this.title, {this.notifies = false});

  final String title;

  /// Shows a red dot while it has items not yet seen.
  final bool notifies;

  /// GitHub searches whose results add up to this kind.
  List<String> queries(String login) => switch (this) {
    assignedIssues => ['is:open is:issue archived:false assignee:$login'],
    actionPrs => [
      'is:open is:pr archived:false review-requested:$login',
      'is:open is:pr archived:false assignee:$login',
    ],
    createdPrs => ['is:open is:pr archived:false author:$login'],
  };

  /// The same items on github.com.
  Uri url(String login) => switch (this) {
    assignedIssues => Uri.https('github.com', '/issues', {
      'q': 'is:open is:issue archived:false assignee:$login',
    }),
    actionPrs => Uri.https('github.com', '/pulls', {
      'q':
          'is:open is:pr archived:false '
          '(review-requested:$login OR assignee:$login)',
    }),
    createdPrs => Uri.https('github.com', '/pulls', {
      'q': 'is:open is:pr archived:false author:$login',
    }),
  };
}

/// Counts for each [WorkKind] and which of them have new items. Items gone
/// since (closed, merged, unassigned) never light the dot.
class MyWork extends ChangeNotifier {
  MyWork(this.github, this.store);

  final GitHubIssues github;
  final WatchStore store;

  String? _login;
  final _results = <WorkKind, SearchResult>{};

  /// Items already seen per "login:kind"; loaded once.
  Map<String, Set<String>>? _seen;
  int _generation = 0;
  bool _disposed = false;

  /// Null until loaded for the current account.
  int? count(WorkKind kind) => _results[kind]?.count;

  bool hasNew(WorkKind kind) {
    final result = _results[kind];
    final seen = _seen?[_seenKey(kind)];
    if (!kind.notifies || result == null || seen == null) return false;
    return result.ids.any((id) => !seen.contains(id));
  }

  String _seenKey(WorkKind kind) => '${_login?.toLowerCase()}:${kind.name}';

  /// Reloads every count for [login]; a failed search keeps its last count.
  Future<void> refresh(String login) async {
    if (login != _login) {
      _login = login;
      _results.clear();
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
              _results[kind] = result;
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
    super.dispose();
  }
}
