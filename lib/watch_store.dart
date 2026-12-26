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
    loadWarning = '無法讀取本機設定，目前顯示預設監控項目。';
    return issueWatches;
  }

  Future<void> save(List<IssueWatch> watches) async {
    await file.parent.create(recursive: true);
    final temporary = File('${file.path}.$pid.tmp');
    try {
      await temporary.writeAsString(
        const JsonEncoder.withIndent('  ').convert(watches),
        flush: true,
      );
      await temporary.rename(file.path);
      loadWarning = null;
    } finally {
      if (await temporary.exists()) await temporary.delete();
    }
  }
}
