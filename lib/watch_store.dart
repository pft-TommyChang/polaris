import 'dart:convert';
import 'dart:io';

import 'github_issues.dart';
import 'view_settings.dart';

class WatchStore {
  WatchStore(this.file);

  final File file;
  String? loadWarning;

  Future<List<IssueWatch>> load() async {
    try {
      if (!await file.exists()) return const [];
      final entries = jsonDecode(await file.readAsString()) as List;
      // The same repo + tags may be watched more than once. Older files
      // listed a repo once per assignee / status; those entries all read as
      // the same watch, so keep only the first of them.
      final watches = <IssueWatch>[];
      for (final entry in entries.cast<Map<String, dynamic>>()) {
        final watch = IssueWatch.fromJson(entry);
        final legacy =
            entry.containsKey('assignee') || entry.containsKey('status');
        if (legacy && watches.contains(watch)) continue;
        watches.add(watch);
      }
      return watches;
    } on FormatException {
      return _recoverEmpty();
    } on TypeError {
      return _recoverEmpty();
    } on FileSystemException {
      return _recoverEmpty();
    }
  }

  List<IssueWatch> _recoverEmpty() {
    loadWarning = 'Unable to read local settings. Showing default watches.';
    return const [];
  }

  Future<void> save(List<IssueWatch> watches) async {
    await _enqueue(() => _write(file, watches));
    loadWarning = null;
  }

  File get _viewFile => File('${file.parent.path}/view.json');

  Future<Map<String, dynamic>> _readView() async {
    try {
      if (!await _viewFile.exists()) return {};
      return Map<String, dynamic>.from(
        jsonDecode(await _viewFile.readAsString()) as Map,
      );
    } on Object {
      return {};
    }
  }

  /// Saved under a new name since the RD / QA status presets went away:
  /// what they left in "hiddenStatuses" is ignored, so every status shows.
  static const _hiddenStatusesKey = 'statusFilterHidden';

  /// Statuses the user hid (Setting → Status); null if never saved, so
  /// every status shows.
  Future<Set<String>?> loadHiddenStatuses() async {
    try {
      final statuses = (await _readView())[_hiddenStatusesKey] as List?;
      return statuses == null ? null : {for (final s in statuses) '$s'};
    } on Object {
      return null;
    }
  }

  /// Settings page choices; defaults if never saved or unreadable.
  Future<ViewSettings> loadViewSettings() async {
    try {
      final json = (await _readView())['display'];
      return json is Map
          ? ViewSettings.fromJson(Map<String, dynamic>.from(json))
          : const ViewSettings();
    } on Object {
      return const ViewSettings();
    }
  }

  Future<void> saveViewSettings(ViewSettings settings) =>
      _updateView('display', settings.toJson());

  Future<void> saveHiddenStatuses(Set<String> hidden) =>
      _updateView(_hiddenStatusesKey, hidden.toList()..sort());

  static const _seenWorkKey = 'seenWork';
  static const _seenUnassignedKey = 'seenUnassigned';

  /// Toolbar counters' items already seen, per "login:kind".
  Future<Map<String, Set<String>>> loadSeenWork() => _loadSeen(_seenWorkKey);

  Future<void> saveSeenWork(Map<String, Set<String>> seen) =>
      _saveSeen(_seenWorkKey, seen);

  /// Watched repos' unassigned issue numbers already seen, per repo key.
  Future<Map<String, Set<String>>> loadSeenUnassigned() =>
      _loadSeen(_seenUnassignedKey);

  Future<void> saveSeenUnassigned(Map<String, Set<String>> seen) =>
      _saveSeen(_seenUnassignedKey, seen);

  Future<Map<String, Set<String>>> _loadSeen(String key) async {
    try {
      final json = (await _readView())[key];
      if (json is! Map) return {};
      return {
        for (final MapEntry(:key, :value) in json.entries)
          '$key': {for (final id in value as List) '$id'},
      };
    } on Object {
      return {};
    }
  }

  Future<void> _saveSeen(String key, Map<String, Set<String>> seen) =>
      _updateView(key, {
        for (final MapEntry(:key, :value) in seen.entries) key: value.toList(),
      });

  Future<void> _updateView(String key, Object value) => _enqueue(
    () async => _write(_viewFile, {...await _readView(), key: value}),
  );

  // Writes run one at a time: rapid toggles must not interleave
  // read-modify-write cycles or share the temporary file.
  Future<void> _writes = Future.value();

  Future<void> _enqueue(Future<void> Function() write) {
    final next = _writes.catchError((Object _) {}).then((_) => write());
    _writes = next;
    return next;
  }

  Future<void> _write(File target, Object json) async {
    await target.parent.create(recursive: true);
    final temporary = File('${target.path}.$pid.tmp');
    try {
      await temporary.writeAsString(
        const JsonEncoder.withIndent('  ').convert(json),
        flush: true,
      );
      await temporary.rename(target.path);
    } finally {
      if (await temporary.exists()) await temporary.delete();
    }
  }
}
