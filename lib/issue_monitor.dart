import 'dart:async';

import 'package:flutter/foundation.dart';

import 'github_issues.dart';

class WatchedIssues {
  const WatchedIssues(this.watch, {this.snapshot, this.failure});

  final IssueWatch watch;
  final IssueSnapshot? snapshot;
  final GitHubFailure? failure;
  String? get error => failure?.message;

  WatchedIssues withLabels(Set<String>? labels) => labels == null
      ? this
      : WatchedIssues(
          watch,
          snapshot: snapshot?.withLabels(labels),
          failure: failure,
        );
  int? get count => snapshot?.count;
}

class IssueMonitor extends ChangeNotifier {
  IssueMonitor({
    required this.openIssues,
    List<IssueWatch> watches = const [],
    this.networkRetryDelays = const [
      Duration(seconds: 5),
      Duration(seconds: 15),
    ],
    Duration? interval = defaultInterval,
  }) : _watches = List.of(watches),
       _interval = interval {
    _syncRepositories();
  }

  static const defaultInterval = Duration(minutes: 10);

  /// Time between auto-refreshes; `null` turns auto-refresh off.
  Duration? get interval => _interval;
  Duration? _interval;
  set interval(Duration? value) {
    if (value == _interval) return;
    _interval = value;
    if (!_started || _disposed) return;
    _timer?.cancel();
    _scheduleAutoRefresh();
    notifyListeners();
  }

  bool _started = false;
  final Future<IssueSnapshot> Function(String repository) openIssues;

  /// Runs when a refresh finds unassigned issues in [repository] that
  /// weren't unassigned on its previous load (the card's red badge goes
  /// up; a macOS notification). Never on a repo's first load.
  void Function(String repository, List<GitHubIssue> issues)? onNewUnassigned;

  /// Waits before retrying a network failure (e.g. Wi-Fi still reconnecting
  /// after the Mac wakes). Account failures are reported immediately.
  final List<Duration> networkRetryDelays;
  List<IssueWatch> _watches;
  Map<String, WatchedIssues> _repositories = {};

  List<IssueWatch> get watches => List.unmodifiable(_watches);
  Iterable<WatchedIssues> get repositories => _repositories.values;

  Timer? _timer;
  DateTime? _nextAutoRefresh;
  DateTime? get nextAutoRefresh => _nextAutoRefresh;
  DateTime? lastCompleteRefresh;
  bool refreshing = false;
  bool _disposed = false;

  Set<String> get statuses => {
    for (final repo in repositories)
      for (final issue in repo.snapshot?.issues ?? const <GitHubIssue>[])
        issue.status ?? '',
  };

  void start() {
    if (_disposed || _started) return;
    _started = true;
    _scheduleAutoRefresh();
    unawaited(refresh());
  }

  void _scheduleAutoRefresh() {
    final interval = _interval;
    if (interval == null) {
      _timer = null;
      _nextAutoRefresh = null;
      return;
    }
    _nextAutoRefresh = DateTime.now().add(interval);
    _timer = Timer(interval, () {
      _scheduleAutoRefresh();
      if (refreshing || _repositories.isEmpty) {
        notifyListeners();
      } else {
        unawaited(refresh());
      }
    });
  }

  void _syncRepositories() {
    final current = <String, WatchedIssues>{};
    for (final watch in _watches) {
      current.putIfAbsent(
        watch.repoKey,
        () =>
            _repositories[watch.repoKey] ??
            WatchedIssues(IssueWatch(watch.repository)),
      );
    }
    _repositories = current;
  }

  void replaceWatches(List<IssueWatch> watches) {
    if (_disposed || listEquals(watches, _watches)) return;

    final previous = _repositories;
    _watches = List.of(watches);
    _syncRepositories();

    final added = _repositories.entries
        .where((entry) => !previous.containsKey(entry.key))
        .map((entry) => entry.value)
        .toList();
    if (added.isNotEmpty && !refreshing) {
      unawaited(
        _refresh(added, complete: added.length == _repositories.length),
      );
      return;
    }
    notifyListeners();
  }

  /// Moves the watch card at [oldIndex] to [newIndex] (indices as in
  /// [ReorderableList.onReorder]) and returns the reordered watches.
  List<IssueWatch> moveWatch(int oldIndex, int newIndex) {
    final reordered = List.of(_watches);
    if (newIndex > oldIndex) newIndex--;
    reordered.insert(newIndex, reordered.removeAt(oldIndex));
    replaceWatches(reordered);
    return reordered;
  }

  /// Issues for one watch card: its repo's issues narrowed to its tags.
  WatchedIssues cardFor(IssueWatch watch) {
    final repo = _repositories[watch.repoKey];
    return WatchedIssues(
      watch,
      snapshot: repo?.snapshot?.withLabels(watch.labels),
      failure: repo?.failure,
    );
  }

  WatchedIssues resultFor(IssueWatch watch) {
    final repo = _repositories[watch.repoKey];
    return WatchedIssues(
      watch,
      snapshot: repo?.snapshot?.forWatch(watch),
      failure: repo?.failure,
    );
  }

  int? countFor([String? status]) {
    if (repositories.any((repo) => repo.snapshot == null)) return null;
    return repositories.fold<int>(0, (total, repo) {
      final issues = repo.snapshot!.issues;
      return total +
          (status == null
              ? issues.length
              : issues.where((issue) => (issue.status ?? '') == status).length);
    });
  }

  Future<void> refresh() => _refresh(repositories.toList(), complete: true);

  Future<void> _refresh(
    List<WatchedIssues> pending, {
    required bool complete,
  }) async {
    if (_disposed || refreshing || pending.isEmpty) return;
    refreshing = true;
    notifyListeners();

    // Apply results only to repos that still exist. A repo added mid-refresh
    // gets its own request before the refresh finishes.
    while (pending.isNotEmpty) {
      final results = await Future.wait(pending.map(_refreshRepo));
      if (_disposed) return;

      for (final result in results) {
        final key = result.watch.repoKey;
        if (_repositories[key] case final previous?) {
          _repositories[key] = result;
          _reportNewUnassigned(previous, result);
        }
      }
      pending = repositories
          .where((repo) => repo.snapshot == null && repo.error == null)
          .toList();
    }

    if (complete &&
        _repositories.isNotEmpty &&
        repositories.every(
          (repo) => repo.error == null && repo.snapshot != null,
        )) {
      lastCompleteRefresh = DateTime.now();
    }
    refreshing = false;
    notifyListeners();
  }

  void _reportNewUnassigned(WatchedIssues previous, WatchedIssues result) {
    final (before, after) = (previous.snapshot, result.snapshot);
    final onNew = onNewUnassigned;
    if (before == null || after == null || result.failure != null) return;
    if (onNew == null || identical(before, after)) return;
    final known = {
      for (final issue in before.issues)
        if (issue.assignees.isEmpty) issue.number,
    };
    final fresh = [
      for (final issue in after.issues)
        if (issue.assignees.isEmpty && !known.contains(issue.number)) issue,
    ];
    if (fresh.isNotEmpty) onNew(result.watch.repository, fresh);
  }

  Future<IssueSnapshot> _openIssuesWithRetry(String repository) async {
    for (final delay in networkRetryDelays) {
      try {
        return await openIssues(repository);
      } on GitHubFailure catch (failure) {
        if (failure.isAccountIssue || _disposed) rethrow;
      }
      await Future<void>.delayed(delay);
    }
    return openIssues(repository);
  }

  Future<WatchedIssues> _refreshRepo(WatchedIssues repo) async {
    try {
      final snapshot = await _openIssuesWithRetry(repo.watch.repository);
      return WatchedIssues(repo.watch, snapshot: snapshot);
    } on GitHubFailure catch (failure) {
      return WatchedIssues(
        repo.watch,
        snapshot: repo.snapshot,
        failure: failure,
      );
    } on Exception {
      return WatchedIssues(
        repo.watch,
        snapshot: repo.snapshot,
        failure: const GitHubFailure('Unable to load GitHub issues.'),
      );
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _timer?.cancel();
    super.dispose();
  }
}
