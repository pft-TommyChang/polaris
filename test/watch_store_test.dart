import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:polaris/github_issues.dart';
import 'package:polaris/watch_store.dart';

void main() {
  test(
    'saves repo, assignee and status across launches, including an empty configuration',
    () async {
      final directory = await Directory.systemTemp.createTemp('polaris-test-');
      addTearDown(() => directory.delete(recursive: true));
      final file = File('${directory.path}/watches.json');
      final store = WatchStore(file);

      expect(await store.load(), issueWatches);

      const custom = [
        IssueWatch('example/repo'),
        IssueWatch('example/another', 'example-user', 'Todo'),
      ];
      await store.save(custom);
      expect(await WatchStore(file).load(), custom);

      await store.save([]);
      expect(await WatchStore(file).load(), isEmpty);
    },
  );
}
