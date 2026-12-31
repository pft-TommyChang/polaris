import 'package:flutter_test/flutter_test.dart';
import 'package:polaris/github_issues.dart';
import 'package:polaris/issue_monitor.dart';

void main() {
  test('assigneeMismatch: In review without QA or with RD, Todo with QA', () {
    const qa = {'carol', 'dave'};
    const rd = {'alice', 'bob'};
    GitHubIssue issue(
      List<String> assignees, {
      String status = 'In review',
      String author = 'carol',
    }) => GitHubIssue.fromJson({
      ..._issue(1, assignees: assignees, status: status),
      'user': {'login': author},
    });

    // "kind → fix" (fix "-" when there's none); null when they match.
    String? check(
      GitHubIssue issue, {
      Set<String>? qa = qa,
      Set<String>? rd = rd,
    }) => switch (issue.assigneeMismatch(qa: qa, rd: rd)) {
      final m? => '${m.kind.name} → ${m.fix?.join(',') ?? '-'}',
      null => null,
    };

    // Opened by QA, nobody from QA on it: just the creator.
    expect(check(issue(['Alice'])), 'noQaInReview → carol');
    // QA on it with RD: RD comes off, whoever else stays.
    expect(check(issue(['Alice', 'dave', 'erin'])), 'rdInReview → dave,erin');
    // Opened by someone else, RD alongside others: RD comes off too.
    expect(check(issue(['bob', 'erin'], author: 'erin')), 'rdInReview → erin');
    // Only RD and nothing else to hand to: never left unassigned.
    expect(check(issue(['bob'], author: 'erin')), isNull);
    // No RD on it: matches.
    expect(check(issue(['dave'])), isNull);
    // Todo with QA alongside others: QA comes off.
    expect(check(issue(['alice', 'Dave'], status: 'Todo')), 'qaInTodo → alice');
    // Todo with only QA: flagged, but nobody to hand it to.
    expect(check(issue(['dave'], status: 'Todo')), 'qaInTodo → -');
    // Todo without QA, or another status: matches.
    expect(check(issue(['alice'], status: 'Todo')), isNull);
    expect(check(issue(['dave'], status: 'In progress')), isNull);
    // RD not loaded: only the QA cases.
    expect(check(issue(['alice', 'dave']), rd: null), isNull);
    expect(check(issue(['alice']), rd: null), 'noQaInReview → carol');
    // QA not loaded: no Todo case.
    expect(check(issue(['dave'], status: 'Todo'), qa: null), isNull);

    // Or the status, assignees kept: In review back to Todo, Todo on
    // to In review (the only fix with just QA).
    String? status(GitHubIssue issue) =>
        issue.assigneeMismatch(qa: qa, rd: rd)?.status;
    expect(status(issue(['Alice'])), 'Todo');
    expect(status(issue(['Alice', 'dave'])), 'Todo');
    expect(status(issue(['dave'], status: 'Todo')), 'In review');
    expect(
      issue(['dave'], status: 'Todo').assigneeMismatch(qa: qa, rd: rd)!.fixable,
      isTrue,
    );
  });

  test(
    'reports issues that newly became unassigned, not on first load',
    () async {
      var issues = [
        _issue(1),
        _issue(2, assignees: ['alice']),
      ];
      final monitor = IssueMonitor(
        watches: [const IssueWatch.tagged('example/a')],
        openIssues: (_) async => IssueSnapshot.fromRepository(issues),
      );
      addTearDown(monitor.dispose);
      final reported = <(String, List<int>)>[];
      monitor.onNewUnassigned = (repo, fresh) => reported.add((
        repo,
        [for (final issue in fresh) issue.number]..sort(),
      ));

      await monitor.refresh();
      expect(reported, isEmpty); // baseline

      issues = [
        _issue(1),
        _issue(2),
        _issue(3),
        _issue(4, assignees: ['bob']),
      ];
      await monitor.refresh();
      expect(reported, hasLength(1));
      expect(reported.single.$1, 'example/a');
      expect(reported.single.$2, [2, 3]);

      await monitor.refresh();
      expect(reported, hasLength(1)); // nothing new
    },
  );

  test('moves one watch card, even on a repo watched twice', () {
    const a = IssueWatch.tagged('example/a');
    const aBug = IssueWatch.tagged('example/a', {'bug'});
    const b = IssueWatch.tagged('example/b');
    final monitor = IssueMonitor(
      watches: [a, b, aBug],
      openIssues: (_) async => IssueSnapshot(const []),
    );
    addTearDown(monitor.dispose);

    expect(monitor.moveWatch(0, 3), [b, aBug, a]);
    expect(monitor.watches, [b, aBug, a]);
    // Both watches on example/a share one fetched repo.
    expect(monitor.repositories, hasLength(2));
    expect(monitor.moveWatch(2, 0), [a, b, aBug]);
  });

  test('narrows each watch card to its tags', () async {
    const all = IssueWatch.tagged('example/a');
    const bug = IssueWatch.tagged('example/a', {'bug'});
    final monitor = IssueMonitor(
      watches: [all, bug],
      openIssues: (_) async => IssueSnapshot.fromRepository([
        _issue(1, labels: ['bug']),
        _issue(2),
      ]),
    );
    addTearDown(monitor.dispose);

    await monitor.refresh();
    expect(monitor.cardFor(all).count, 2);
    expect(monitor.cardFor(bug).count, 1);
  });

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
        networkRetryDelays: const [],
        openIssues: (repository) async {
          if (failFirst && repository == first.repository) {
            throw const GitHubFailure('GitHub connection failed');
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
      expect(monitor.resultFor(first).error, 'GitHub connection failed');
      expect(monitor.resultFor(second).count, 2);
      expect(monitor.countFor(), 3);
    },
  );

  test('retries network failures but not account failures', () async {
    const network = IssueWatch('example/network');
    const account = IssueWatch('example/account');
    final calls = <String, int>{};
    final monitor = IssueMonitor(
      watches: [network, account],
      networkRetryDelays: const [Duration.zero, Duration.zero],
      openIssues: (repository) async {
        final call = calls[repository] = (calls[repository] ?? 0) + 1;
        if (repository == account.repository) {
          throw const GitHubFailure(
            'Signed out',
            problem: GitHubProblem.signedOut,
          );
        }
        if (call < 3) throw const GitHubFailure('Offline');
        return IssueSnapshot.fromRepository([_issue(1)]);
      },
    );
    addTearDown(monitor.dispose);

    await monitor.refresh();

    expect(calls[network.repository], 3);
    expect(monitor.resultFor(network).error, isNull);
    expect(monitor.resultFor(network).count, 1);
    expect(calls[account.repository], 1);
    expect(monitor.resultFor(account).error, 'Signed out');
  });

  test('classifies real gh error output for the help steps', () {
    GitHubProblem problem(String output) =>
        GitHubFailure.fromOutput(output).problem;

    // gh with no sign-in at all.
    expect(
      problem(
        'To get started with GitHub CLI, please run:  gh auth login\n'
        'Alternatively, populate the GH_TOKEN environment variable.',
      ),
      GitHubProblem.signedOut,
    );
    // Revoked or expired token.
    expect(problem('gh: Bad credentials (HTTP 401)'), GitHubProblem.signedOut);
    // Organization SSO not authorized for this token.
    expect(
      problem(
        'gh: Resource protected by organization SAML enforcement. You must '
        'grant your OAuth token access to this organization. (HTTP 403)',
      ),
      GitHubProblem.sso,
    );
    expect(problem('gh: Not Found (HTTP 404)'), GitHubProblem.noAccess);
    expect(
      problem('gh: API rate limit exceeded (HTTP 403)'),
      GitHubProblem.rateLimit,
    );
    expect(problem('dial tcp: lookup api.github.com'), GitHubProblem.network);

    expect(
      const GitHubFailure('x', problem: GitHubProblem.sso).needsSignIn,
      isFalse,
    );
    expect(
      const GitHubFailure('x', problem: GitHubProblem.ghMissing).needsSignIn,
      isTrue,
    );
  });
}

Map<String, Object?> _issue(
  int number, {
  List<String> assignees = const [],
  String? status,
  String state = 'open',
  bool pullRequest = false,
  List<String> labels = const [],
}) => {
  'number': number,
  'title': 'Issue $number',
  'updated_at': '2026-12-23T09:41:53Z',
  'labels': [
    for (final name in labels) {'name': name},
  ],
  'state': state,
  'is_pull_request': pullRequest,
  'assignees': [
    for (final login in assignees) {'login': login},
  ],
  'status': status == null ? null : {'name': status},
};
