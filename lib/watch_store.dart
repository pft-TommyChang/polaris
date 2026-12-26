import 'dart:convert';
import 'dart:io';

import 'github_issues.dart';

class WatchStore {
  WatchStore(this.file);

  final File file;
  String? loadWarning;

  Future<List<IssueWatch>> load() async {
    try {
      if (!await file.exists()) return issueWatches;
      final entries = jsonDecode(await file.readAsString()) as List;
      return {
        for (final entry in entries)
          IssueWatch.fromJson(entry as Map<String, dynamic>),
      }.toList();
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
    await _write(file, watches);
    loadWarning = null;
  }

  File get _viewFile => File('${file.parent.path}/view.json');

  /// Statuses the user hid in the toolbar filter; empty if never saved.
  Future<Set<String>> loadHiddenStatuses() async {
    try {
      if (!await _viewFile.exists()) return {};
      final json = jsonDecode(await _viewFile.readAsString()) as Map;
      return {for (final status in json['hiddenStatuses'] as List) '$status'};
    } on Object {
      return {};
    }
  }

  Future<void> saveHiddenStatuses(Set<String> hidden) =>
      _write(_viewFile, {'hiddenStatuses': hidden.toList()..sort()});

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
