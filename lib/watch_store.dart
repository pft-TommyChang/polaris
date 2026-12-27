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
      if (!await file.exists()) return issueWatches;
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
      return _recoverDefaults();
    } on TypeError {
      return _recoverDefaults();
    } on FileSystemException {
      return _recoverDefaults();
    }
  }

  List<IssueWatch> _recoverDefaults() {
    loadWarning = 'Unable to read local settings. Showing default watches.';
    return issueWatches;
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

  /// Statuses the user hid in the toolbar filter; empty if never saved.
  Future<Set<String>> loadHiddenStatuses() async {
    try {
      final statuses = (await _readView())['hiddenStatuses'] as List?;
      return {for (final status in statuses ?? const []) '$status'};
    } on Object {
      return {};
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
      _updateView('hiddenStatuses', hidden.toList()..sort());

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
