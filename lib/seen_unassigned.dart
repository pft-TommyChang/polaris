import 'package:flutter/foundation.dart';

import 'issue_monitor.dart';
import 'watch_store.dart';

/// Watched repos' unassigned issues already seen, for the Dock badge's New
/// Issues (Setting → Badge): a card's red badge opened, or a New Issues
/// notification clicked. A repo's first load only sets the baseline.
class SeenUnassigned extends ChangeNotifier {
  SeenUnassigned(this.store);

  final WatchStore store;

  /// Issue numbers seen per repo key; null until loaded.
  Map<String, Set<String>>? _seen;
  bool _disposed = false;

  Future<void> load() async {
    _seen ??= await store.loadSeenUnassigned();
    _notify();
  }

  static Set<String> _unassigned(WatchedIssues repo) => {
    for (final issue in repo.snapshot?.issues ?? const [])
      if (issue.assignees.isEmpty) '${issue.number}',
  };

  /// Repos loaded for the first time: what's unassigned now counts as seen.
  void baseline(Iterable<WatchedIssues> repos) {
    final seen = _seen;
    if (seen == null) return;
    var changed = false;
    for (final repo in repos) {
      if (repo.snapshot == null || seen.containsKey(repo.watch.repoKey)) {
        continue;
      }
      seen[repo.watch.repoKey] = _unassigned(repo);
      changed = true;
    }
    if (changed) _save();
  }

  /// How many of [repos]' unassigned issues weren't seen yet.
  int unseen(Iterable<WatchedIssues> repos) {
    final seen = _seen;
    if (seen == null) return 0;
    var count = 0;
    for (final repo in repos) {
      final known = seen[repo.watch.repoKey];
      if (known == null) continue;
      count += _unassigned(repo).where((id) => !known.contains(id)).length;
    }
    return count;
  }

  /// [repo]'s unassigned issues were looked at.
  void markSeen(WatchedIssues repo) {
    final seen = _seen;
    if (seen == null || repo.snapshot == null) return;
    seen[repo.watch.repoKey] = _unassigned(repo);
    _save();
    _notify();
  }

  void _save() => store.saveSeenUnassigned(_seen!).ignore();

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
