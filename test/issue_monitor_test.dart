import 'package:flutter_test/flutter_test.dart';
import 'package:polaris/github_issues.dart';
import 'package:polaris/issue_monitor.dart';

void main() {
  test(
    'fetches each repo once and filters its complete open issues locally',
    () async {
      const repo = 'example/first';
      const alice = IssueWatch(repo, 'Alice', 'Todo');
      const bob = IssueWatch(repo, 'bob');
      const unassigned = IssueWatch(repo, '', '');
      final requested = <String>[];
      final snapshot = IssueSnapshot.fromRepository([
        _issue(1, assignees: ['alice', 'bob'], status: 'Todo'),
        _issue(2),
        _issue(3, state: 'closed'),
        _issue(4, pullRequest: true),
        _issue(1, assignees: ['alice', 'bob'], status: 'Todo'),
      ]);
      final monitor = IssueMonitor(
        watches: [const IssueWatch(repo), alice, bob],
        openIssues: (repository) async {
          requested.add(repository);
          return snapshot;
        },
      );
      addTearDown(monitor.dispose);

      await monitor.refresh();
      expect(requested, [repo]);
      expect(monitor.countFor(), 2);
      expect(monitor.countFor('Todo'), 1);
      expect(monitor.resultFor(alice).snapshot!.issues.single.number, 1);
      expect(monitor.resultFor(bob).snapshot!.issues.single.number, 1);
      expect(monitor.resultFor(unassigned).snapshot!.issues.single.number, 2);
    },
  );

  test(
    'retains a failed repo snapshot and updates repos that succeed',
    () async {
      const first = IssueWatch('example/first');
      const second = IssueWatch('example/second');
      var failFirst = false;
      final monitor = IssueMonitor(
        watches: [first, second],
        openIssues: (repository) async {
          if (failFirst && repository == first.repository) {
            throw const GitHubFailure('GitHub 連線失敗');
          }
          return IssueSnapshot.fromRepository([
            _issue(1),
            if (failFirst) _issue(2),
          ]);
        },
      );
      addTearDown(monitor.dispose);

      await monitor.refresh();
      final firstRefresh = monitor.lastCompleteRefresh;
      expect(firstRefresh, isNotNull);
      expect(monitor.countFor(), 2);

      failFirst = true;
      await monitor.refresh();

      expect(monitor.lastCompleteRefresh, firstRefresh);
      expect(monitor.resultFor(first).count, 1);
      expect(monitor.resultFor(first).error, 'GitHub 連線失敗');
      expect(monitor.resultFor(second).count, 2);
      expect(monitor.countFor(), 3);
    },
  );
}

Map<String, Object?> _issue(
  int number, {
  List<String> assignees = const [],
  String? status,
  String state = 'open',
  bool pullRequest = false,
}) => {
  'number': number,
  'title': 'Issue $number',
  'updated_at': '2026-12-23T09:41:53Z',
  'labels': [],
  'state': state,
  'is_pull_request': pullRequest,
  'assignees': [
    for (final login in assignees) {'login': login},
  ],
  'status': status == null ? null : {'name': status},
};
