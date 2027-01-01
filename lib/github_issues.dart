import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'updater.dart';

/// Everyday bug-tracking tags (type, severity, platform, app). Everything
/// else counts as a feature tag; lists show features first.
const basicTags = {'bug', 's1', 's2', 's3', 'ios', 'android', 'ycp'};

/// A [basicTags] tag, or `''` (no labels).
bool isBasicTag(String name) =>
    name.isEmpty || basicTags.contains(name.toLowerCase());

/// A login without the "pft-" company prefix, as shown in charts and lists.
String shortLogin(String login) =>
    login.startsWith('pft-') ? login.substring(4) : login;

String plural(int count, String noun) =>
    '$count ${count == 1 ? noun : '${noun}s'}';

extension IssueStatusLabel on String {
  String get statusLabel => switch (toLowerCase()) {
    '' => 'No status',
    'in review' => 'Review',
    _ => this,
  };
}

class IssueWatch {
  /// A chart / list group inside a repo (one member, one status, …).
  const IssueWatch(this.repository, [this.assignee, this.status])
    : labels = null;

  /// A user-configured watch: a repo plus the tags it reports on.
  /// `null` [labels] means All labels; `''` stands for issues without labels.
  const IssueWatch.tagged(this.repository, [this.labels])
    : assignee = null,
      status = null;

  /// Reads a saved watch; older assignee / status fields are ignored.
  factory IssueWatch.fromJson(Map<String, dynamic> json) =>
      IssueWatch.tagged(json['repository'] as String, switch (json['labels']) {
        final List<dynamic> labels => {for (final label in labels) '$label'},
        _ => null,
      });

  final String repository;
  final String? assignee;
  final String? status;
  final Set<String>? labels;

  /// Unique per configured watch (repo + tags); keys its dashboard card.
  String get cardKey => switch (labels) {
    null => repoKey,
    final labels => '$repoKey#${(labels.toList()..sort()).join(',')}',
  };

  String get labelsLabel => switch (labels) {
    null => 'All labels',
    final labels when labels.isEmpty => 'No labels selected',
    final labels =>
      (labels.map((l) => l.isEmpty ? 'No labels' : l).toList()
            ..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase())))
          .join(', '),
  };

  String get repoKey => repository.toLowerCase();
  String get repoName => repository.split('/').last;
  bool get hasFilters => assignee != null || status != null;

  String get name => switch (assignee) {
    null => 'All assignees',
    '' => 'New',
    final login => shortLogin(login),
  };

  String get statusLabel => status?.statusLabel ?? 'All statuses';

  String get query => [
    'is:issue',
    'is:open',
    if (assignee == '')
      'no:assignee'
    else if (assignee != null)
      'assignee:$assignee',
    if (status == '')
      'no:status'
    else if (status != null)
      'status:${jsonEncode(status)}',
  ].join(' ');

  Uri get url => urlWithoutStatuses(const {});

  Uri urlWithoutStatuses(Set<String> hiddenStatuses) =>
      Uri.https('github.com', '/$repository/issues', {
        'q': [
          query,
          if (status == null)
            for (final hidden in hiddenStatuses)
              hidden.isEmpty ? 'has:status' : '-status:${jsonEncode(hidden)}',
        ].join(' '),
      });

  bool includes(GitHubIssue issue) {
    final login = assignee?.toLowerCase();
    final matchesAssignee = switch (login) {
      null => true,
      '' => issue.assignees.isEmpty,
      _ => issue.assignees.any((assignee) => assignee.toLowerCase() == login),
    };
    return matchesAssignee &&
        (status == null || status == (issue.status ?? ''));
  }

  Map<String, Object> toJson() => {
    'repository': repository,
    'labels': ?(labels?.toList()?..sort()),
  };

  (String, String?, String?, String?) get _identity => (
    repoKey,
    assignee?.toLowerCase(),
    status,
    (labels?.toList()?..sort())?.join('\n'),
  );

  @override
  bool operator ==(Object other) =>
      other is IssueWatch && _identity == other._identity;

  @override
  int get hashCode => _identity.hashCode;
}

/// GitHub search terms keeping issues with any of [labels], matching
/// [IssueSnapshot.withLabels]: `label:"a","b"` is an OR list and `''`
/// means `no:label`. `null` (All labels) adds nothing.
String? labelQuery(Set<String>? labels) {
  if (labels == null) return null;
  final named = (labels.where((label) => label.isNotEmpty).toList()..sort())
      .map(jsonEncode)
      .join(',');
  final unlabeled = labels.contains('');
  return switch ((named.isEmpty, unlabeled)) {
    (true, true) => 'no:label',
    (true, false) => null,
    (false, false) => 'label:$named',
    (false, true) => '(label:$named OR no:label)',
  };
}

/// [url] (a GitHub issue search) narrowed to [labels]; see [labelQuery].
Uri withLabelQuery(Uri url, Set<String>? labels) {
  final terms = labelQuery(labels);
  if (terms == null) return url;
  return url.replace(
    queryParameters: {
      ...url.queryParameters,
      'q': '${url.queryParameters['q'] ?? ''} $terms'.trim(),
    },
  );
}

/// [url]'s search narrowed to issues assigned to any of [logins], in
/// GitHub's advanced search syntax: `(assignee:a OR assignee:b)`; `''`
/// means unassigned (`no:assignee`). Null leaves [url] as it is.
Uri withAssigneesQuery(Uri url, Iterable<String>? logins) {
  if (logins == null) return url;
  // Logins are case-insensitive: one term per person, however spelled.
  final byName = <String, String>{};
  for (final login in logins) {
    byName.putIfAbsent(login.toLowerCase(), () => login);
  }
  final sorted = byName.values.toList()
    ..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
  final terms = sorted.isEmpty
      // Nobody from the role on these issues: a search that finds none,
      // like the card's 0.
      ? 'no:assignee assignee:@me'
      : '(${sorted.map((login) => login.isEmpty ? 'no:assignee' : 'assignee:$login').join(' OR ')})';
  return url.replace(
    queryParameters: {
      ...url.queryParameters,
      'q': '${url.queryParameters['q'] ?? ''} $terms'.trim(),
    },
  );
}

typedef GitHubUser = ({String login, String? avatarUrl});

/// A notifications check: whether anything changed since [etag] was read,
/// the tag to send next time, and how long GitHub asks to wait.
typedef NotificationsCheck = ({
  bool changed,
  String? etag,
  Duration wait,

  /// The unread threads (first page) when [changed]; null when unchanged.
  List<GitHubNotification>? unread,
});

/// An unread thread in the account's GitHub notifications: one issue, PR
/// or discussion, whatever happened in it last.
typedef GitHubNotification = ({
  String id,

  /// Why it reached me: `mention`, `team_mention`, `assign`, `comment`…
  String reason,
  String title,

  /// "owner/name".
  String repository,

  /// `Issue`, `PullRequest`, `Discussion`…
  String type,

  /// The issue or PR on github.com (the repo's page when unknown).
  Uri url,

  /// The API address of its latest comment (or the issue itself), if any.
  String? latestComment,
  DateTime updatedAt,
});

/// A comment (or an issue's own text): who wrote it, what it says, and
/// where it is on github.com.
typedef GitHubComment = ({String author, String body, Uri url});

/// The unread threads in a `GET /notifications` answer.
List<GitHubNotification> parseNotifications(Object? json) => [
  if (json is List)
    for (final thread in json.whereType<Map<String, dynamic>>())
      if (thread['unread'] != false) _parseThread(thread),
];

GitHubNotification _parseThread(Map<String, dynamic> thread) {
  final subject = thread['subject'] as Map<String, dynamic>? ?? const {};
  final repository =
      (thread['repository'] as Map<String, dynamic>?)?['full_name']
          as String? ??
      '';
  return (
    id: '${thread['id']}',
    reason: thread['reason'] as String? ?? '',
    title: subject['title'] as String? ?? '',
    repository: repository,
    type: subject['type'] as String? ?? '',
    url: webUrlOf(subject['url'] as String?, repository),
    latestComment: subject['latest_comment_url'] as String?,
    updatedAt:
        DateTime.tryParse(thread['updated_at'] as String? ?? '') ??
        DateTime.now(),
  );
}

/// An API address (`api.github.com/repos/o/r/issues/1`, `…/pulls/1`) on
/// github.com (`github.com/o/r/issues/1`, `…/pull/1`); the repo's page
/// when there's none or it's something else.
Uri webUrlOf(String? api, String repository) {
  final segments = api == null ? null : Uri.tryParse(api)?.pathSegments;
  return switch (segments) {
    ['repos', final owner, final name, 'issues', final number] => Uri.https(
      'github.com',
      '/$owner/$name/issues/$number',
    ),
    ['repos', final owner, final name, 'pulls', final number] => Uri.https(
      'github.com',
      '/$owner/$name/pull/$number',
    ),
    _ => Uri.https('github.com', '/$repository'),
  };
}

/// Search results: how many match, and the matched items' ids.
typedef SearchResult = ({
  int count,
  Set<String> ids,

  /// What each id is, for a notification about it; may miss some ids.
  Map<String, SearchItem> items,
});

/// One issue or PR found by [GitHubIssues.searchAll].
typedef SearchItem = ({String title, Uri url, String repository, int number});

/// Where Polaris itself is released (Setting → About → Check for updates).
const polarisRepository = 'pft-TommyChang/polaris';

/// A published release: its version without the leading "v", and its page.
typedef GitHubRelease = ({String version, String tag, Uri url});

/// Compares dotted versions number by number ("1.10.0" > "1.9.2"); a
/// leading "v" and any "+build" or "-pre" suffix are ignored.
int compareVersions(String a, String b) {
  List<int> parts(String version) => [
    for (final part
        in version
            .replaceFirst(RegExp('^v'), '')
            .split(RegExp(r'[+-]'))
            .first
            .split('.'))
      int.tryParse(part) ?? 0,
  ];
  final left = parts(a);
  final right = parts(b);
  for (var i = 0; i < left.length || i < right.length; i++) {
    final byPart = (i < left.length ? left[i] : 0).compareTo(
      i < right.length ? right[i] : 0,
    );
    if (byPart != 0) return byPart;
  }
  return 0;
}

/// A repo label: name and GitHub hex color (no `#`).
typedef RepoLabel = ({String name, String? color});

class GitHubIssue {
  GitHubIssue.fromJson(Map<String, dynamic> json)
    : number = json['number'] as int,
      title = json['title'] as String,
      updatedAt = DateTime.parse(json['updated_at'] as String).toLocal(),
      createdAt = DateTime.parse(
        (json['created_at'] ?? json['updated_at']) as String,
      ).toLocal(),
      author = json['user']?['login'] as String?,
      authorAvatar = json['user']?['avatar_url'] as String?,
      assignees = [
        for (final assignee in (json['assignees'] as List? ?? const []))
          assignee['login'] as String,
      ],
      assigneeAvatars = {
        for (final assignee in (json['assignees'] as List? ?? const []))
          if (assignee['avatar_url'] case final String url)
            assignee['login'] as String: url,
      },
      status = json['status']?['name'] as String?,
      labels = [
        for (final label in json['labels'] as List) label['name'] as String,
      ],
      labelColors = {
        for (final label in json['labels'] as List)
          if (label['color'] case final String color)
            label['name'] as String: color,
      };

  final int number;
  final String title;
  final DateTime updatedAt;
  final DateTime createdAt;
  final String? author;
  final String? authorAvatar;
  final List<String> labels;

  /// Label name to GitHub hex color (`d73a4a`, no `#`).
  final Map<String, String> labelColors;
  final List<String> assignees;
  final Map<String, String> assigneeAvatars;
  final String? status;

  /// In review, opened by someone in [qa] (lowercase logins), but with
  /// nobody from [qa] assigned: ready to hand back to its QA creator to
  /// verify.
  bool awaitsQaCreator(Set<String> qa) {
    final creator = author?.toLowerCase();
    return status?.toLowerCase() == 'in review' &&
        creator != null &&
        qa.contains(creator) &&
        !assignees.any((login) => qa.contains(login.toLowerCase()));
  }

  /// Whether this issue's status and its assignees' team don't match (the
  /// card's Assignee check list), and how to fix it; null when they match:
  /// - In review, opened by QA, nobody from QA assigned ([awaitsQaCreator]):
  ///   just its creator;
  /// - In review with someone from [rd] among several assignees: the
  ///   others, RD taken off;
  /// - Todo with someone from [qa] assigned: the others, QA taken off; with
  ///   only QA there's nobody to keep, so no assignee fix.
  /// An assignee fix never leaves it unassigned. Each also has a status fix
  /// that keeps the assignees: In review ones back to Todo (RD still
  /// on it), Todo ones on to In review (QA's turn). [qa] and [rd] are
  /// lowercase logins; null while not loaded.
  AssigneeMismatch? assigneeMismatch({Set<String>? qa, Set<String>? rd}) {
    List<String> without(Set<String> team) => [
      for (final login in assignees)
        if (!team.contains(login.toLowerCase())) login,
    ];
    switch (status?.toLowerCase()) {
      case 'in review':
        if (qa != null && awaitsQaCreator(qa)) {
          return AssigneeMismatch(MismatchKind.noQaInReview, [
            author!,
          ], status: 'Todo');
        }
        if (rd == null) return null;
        final kept = without(rd);
        return kept.isNotEmpty && kept.length < assignees.length
            ? AssigneeMismatch(MismatchKind.rdInReview, kept, status: 'Todo')
            : null;
      case 'todo':
        if (qa == null) return null;
        final kept = without(qa);
        if (kept.length == assignees.length) return null;
        return AssigneeMismatch(
          MismatchKind.qaInTodo,
          kept.isEmpty ? null : kept,
          status: 'In review',
        );
    }
    return null;
  }

  /// Severity from the `S1`/`S2` labels; anything else counts as `S3`.
  String get severity {
    final names = {for (final label in labels) label.toUpperCase()};
    return names.contains('S1')
        ? 'S1'
        : names.contains('S2')
        ? 'S2'
        : 'S3';
  }

  Uri urlFor(String repository) =>
      Uri.https('github.com', '/$repository/issues/$number');
}

/// How an issue's status and its assignees' team don't match.
enum MismatchKind {
  /// In review, opened by QA, but nobody from QA assigned to verify it.
  noQaInReview,

  /// In review, RD still assigned alongside others.
  rdInReview,

  /// Todo, but QA assigned.
  qaInTodo,
}

/// [GitHubIssue.assigneeMismatch]: what's off, and the two ways to fix it.
class AssigneeMismatch {
  const AssigneeMismatch(this.kind, this.fix, {this.status});

  final MismatchKind kind;

  /// The assignees that fix it (null when Polaris can't tell who should
  /// have it).
  final List<String>? fix;

  /// Or the status that fixes it, assignees kept.
  final String? status;

  bool get fixable => fix != null || status != null;
}

const severities = ['S1', 'S2', 'S3'];

extension SeverityQuery on String {
  /// GitHub search terms matching [GitHubIssue.severity].
  String get severityQuery => switch (this) {
    'S1' => 'label:S1',
    'S2' => 'label:S2 -label:S1',
    _ => '-label:S1 -label:S2',
  };
}

class IssueSnapshot {
  const IssueSnapshot(this.issues);

  factory IssueSnapshot.fromRepository(Iterable<dynamic> items) {
    final byNumber = <int, GitHubIssue>{};
    for (final item in items) {
      if (item['is_pull_request'] == true || item['state'] != 'open') continue;
      final issue = GitHubIssue.fromJson(item as Map<String, dynamic>);
      byNumber[issue.number] = issue;
    }
    final issues = byNumber.values.toList()
      ..sort((a, b) {
        final updated = b.updatedAt.compareTo(a.updatedAt);
        return updated == 0 ? b.number.compareTo(a.number) : updated;
      });
    return IssueSnapshot(List.unmodifiable(issues));
  }

  int get count => issues.length;
  final List<GitHubIssue> issues;

  IssueSnapshot withoutStatuses(Set<String> hidden) => hidden.isEmpty
      ? this
      : IssueSnapshot(
          List.unmodifiable(
            issues.where((issue) => !hidden.contains(issue.status ?? '')),
          ),
        );

  /// Issues carrying any of [labels] (`''` matches unlabeled issues);
  /// `null` keeps every issue.
  IssueSnapshot withLabels(Set<String>? labels) => labels == null
      ? this
      : IssueSnapshot(
          List.unmodifiable(
            issues.where(
              (issue) => issue.labels.isEmpty
                  ? labels.contains('')
                  : issue.labels.any(labels.contains),
            ),
          ),
        );

  IssueSnapshot forWatch(IssueWatch watch) => watch.hasFilters
      ? IssueSnapshot(List.unmodifiable(issues.where(watch.includes)))
      : this;
}

/// What went wrong talking to GitHub; picks the help steps shown for it.
enum GitHubProblem {
  /// Connection, timeout or server trouble; clears up by itself.
  network,
  rateLimit,

  /// gh has no (valid) sign-in: run `gh auth login`.
  signedOut,

  /// The organization enforces SAML SSO and the token isn't authorized.
  sso,

  /// Signed in, but the repo is missing or not readable by this account.
  noAccess,

  /// The gh command isn't installed.
  ghMissing,

  /// gh is installed but couldn't be started.
  ghBroken,
}

class GitHubFailure implements Exception {
  const GitHubFailure(
    this.message, {
    this.httpStatus,
    this.summary = "Can't reach GitHub",
    this.problem = GitHubProblem.network,
  });

  final String message;
  final int? httpStatus;

  /// Short one-line form of [message] for the status strip.
  final String summary;

  final GitHubProblem problem;

  /// True for sign-in, permission, or gh setup problems the user must fix;
  /// false for transient network / server problems.
  bool get isAccountIssue => switch (problem) {
    GitHubProblem.network || GitHubProblem.rateLimit => false,
    _ => true,
  };

  /// Fixed by installing gh or signing in, which Polaris can detect itself.
  bool get needsSignIn => switch (problem) {
    GitHubProblem.signedOut ||
    GitHubProblem.ghMissing ||
    GitHubProblem.ghBroken => true,
    _ => false,
  };

  factory GitHubFailure.fromOutput(String output) {
    final message = output.toLowerCase();
    final status = int.tryParse(
      RegExp(r'http (\d{3})').firstMatch(message)?.group(1) ?? '',
    );
    if (message.contains('rate limit') || status == 429) {
      return GitHubFailure(
        'GitHub rate limit reached. Please try again later.',
        httpStatus: status,
        summary: 'GitHub rate limit reached',
        problem: GitHubProblem.rateLimit,
      );
    }
    if (message.contains('gh auth login') ||
        status == 401 ||
        message.contains('bad credentials')) {
      return GitHubFailure(
        'Run gh auth login in Terminal, then refresh.',
        httpStatus: status,
        summary: 'Signed out · run gh auth login',
        problem: GitHubProblem.signedOut,
      );
    }
    // e.g. "Resource protected by organization SAML enforcement" (403).
    if (message.contains('saml') || message.contains('single sign-on')) {
      return GitHubFailure(
        'The organization requires SSO. Authorize your GitHub CLI sign-in '
        'for it, then refresh.',
        httpStatus: status,
        summary: 'SSO authorization needed',
        problem: GitHubProblem.sso,
      );
    }
    if (status == 403 || status == 404 || status == 422) {
      return GitHubFailure(
        'GitHub could not read this data. Make sure the repo exists and the signed-in account has read access.',
        httpStatus: status,
        summary: 'No read access to repo',
        problem: GitHubProblem.noAccess,
      );
    }
    return GitHubFailure(
      'Unable to connect to GitHub. Please try again later.',
      httpStatus: status,
    );
  }
}

class GitHubIssues {
  const GitHubIssues();

  /// Opens the Terminal app, for the sign-in help's commands.
  Future<bool> openTerminal() async {
    try {
      final result = await Process.run('/usr/bin/open', ['-a', 'Terminal']);
      return result.exitCode == 0;
    } on ProcessException {
      return false;
    }
  }

  Future<bool> openInBrowser(Uri url) async {
    try {
      final result = await Process.run('/usr/bin/open', [url.toString()]);
      return result.exitCode == 0;
    } on ProcessException {
      return false;
    }
  }

  /// The signed-in gh account: login and avatar image URL.
  Future<GitHubUser> currentUser() => _api(
    'user',
    (json) => (
      login: json['login'] as String,
      avatarUrl: json['avatar_url'] as String?,
    ),
  );

  Future<List<String>> repositories(String input) {
    final term = input.trim();
    if (term.isEmpty) {
      return _api(
        'user/repos',
        (json) => _repositoryNames(json as List),
        fields: {'sort': 'updated', 'per_page': '40'},
      );
    }

    final url = Uri.tryParse(term);
    final segments = url?.host.toLowerCase() == 'github.com'
        ? url!.pathSegments
        : const <String>[];
    final address = segments.length >= 2 ? segments.take(2).join('/') : term;

    // "owner/" lists that owner's repos.
    final owner = RegExp(r'^([A-Za-z0-9_.-]+)/$').firstMatch(address);
    if (owner != null) {
      return _searchRepositories('user:${owner.group(1)}');
    }

    // "owner/name": that exact repo first (if it exists), then the owner's
    // other repos named like it — "example/app" also lists app-tools.
    final full = RegExp(
      r'^([A-Za-z0-9_.-]+)/([A-Za-z0-9_.-]+)$',
    ).firstMatch(address);
    if (full != null) {
      return _exactThenSimilar(
        address,
        '${full.group(2)} in:name user:${full.group(1)}',
      );
    }

    return _searchRepositories('$term in:name');
  }

  Future<List<String>> _exactThenSimilar(String address, String query) async {
    final exact = _api('repos/$address', (json) => _repositoryNames([json]))
        .catchError(
          (Object _) => const <String>[],
          test: (error) =>
              error is GitHubFailure && error.problem == GitHubProblem.noAccess,
        );
    final similar = _searchRepositories(query);
    // Both requests run at once; Future.wait watches both for errors.
    final [found, named] = await Future.wait([exact, similar]);
    return {...found, ...named}.toList();
  }

  Future<List<String>> _searchRepositories(String query) => _api(
    'search/repositories',
    (json) => _repositoryNames(json['items'] as List),
    fields: {'q': query, 'sort': 'updated', 'per_page': '40'},
  );

  List<String> _repositoryNames(List<dynamic> entries) => [
    for (final repo in entries)
      if (repo['has_issues'] == true) repo['full_name'] as String,
  ];

  Future<List<String>> assignees(String repository) => _api(
    'repos/$repository/assignees',
    (pages) => [
      for (final page in pages as List)
        for (final user in page as List) user['login'] as String,
    ]..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase())),
    paginate: true,
    fields: {'per_page': '100'},
  );

  Future<List<RepoLabel>> labels(String repository) => _api(
    'repos/$repository/labels',
    (pages) => [
      for (final page in pages as List)
        for (final label in page as List)
          (name: label['name'] as String, color: label['color'] as String?),
    ]..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase())),
    paginate: true,
    fields: {'per_page': '100'},
  );

  Future<List<String>> openStatuses(String repository) async {
    try {
      return await _api(
        'repos/$repository/planning-statuses',
        (json) => [
          for (final status in json as List)
            if (!const {
              'completed',
              'not_planned',
              'duplicate',
            }.contains(status['category']))
              status['name'] as String,
        ],
        apiVersion: '2026-03-10',
      );
    } on GitHubFailure catch (error) {
      if (error.httpStatus != 404) rethrow;
      throw const GitHubFailure(
        'GitHub did not return issue statuses for this repo. Make sure the feature is enabled and the signed-in account has read access.',
        summary: 'Issue statuses unavailable',
        problem: GitHubProblem.noAccess,
      );
    }
  }

  /// Open issues / PRs matching any of [queries] (GitHub search syntax),
  /// across every repo the account can read: their count and ids (up to
  /// 100 per query).
  Future<SearchResult> searchAll(List<String> queries) async {
    final pages = await Future.wait([
      for (final query in queries)
        _api(
          'search/issues',
          (json) => (
            total: json['total_count'] as int,
            items: {
              for (final item in json['items'] as List)
                item['node_id'] as String: (
                  title: item['title'] as String? ?? '',
                  url: Uri.parse(item['html_url'] as String? ?? ''),
                  // "https://api.github.com/repos/owner/name"
                  repository: (item['repository_url'] as String? ?? '')
                      .split('/repos/')
                      .last,
                  number: item['number'] as int? ?? 0,
                ),
            },
          ),
          fields: {'q': query, 'per_page': '100'},
        ),
    ]);
    final items = {for (final page in pages) ...page.items};
    final ids = items.keys.toSet();
    final largest = pages.fold(0, (most, page) => max(most, page.total));
    return (count: max(ids.length, largest), ids: ids, items: items);
  }

  /// Whether the account's GitHub notifications changed since the check
  /// that returned [etag] (null: first check, counts as changed). An
  /// unchanged answer (304) is free: it doesn't use the rate limit, so this
  /// can run every minute like Gitify.
  Future<NotificationsCheck> notificationsChanged(String? etag) async {
    final cli = _findCli();
    final ProcessResult result;
    try {
      result = await Process.run(
        cli,
        [
          'api',
          '--hostname',
          'github.com',
          '--include',
          if (etag != null) ...['-H', 'If-None-Match: $etag'],
          'notifications',
        ],
        environment: const {'GH_PROMPT_DISABLED': '1'},
      ).timeout(const Duration(seconds: 30));
    } on ProcessException {
      throw const GitHubFailure(
        'Unable to start GitHub CLI (gh).',
        summary: 'GitHub CLI (gh) failed to start',
        problem: GitHubProblem.ghBroken,
      );
    } on TimeoutException {
      throw const GitHubFailure(
        'GitHub request timed out. Please refresh.',
        summary: 'GitHub request timed out',
      );
    }
    final output = result.stdout as String;
    final status = int.tryParse(
      RegExp(r'^HTTP/\S+ (\d{3})').firstMatch(output)?.group(1) ?? '',
    );
    // gh exits with an error on 304, so the status line decides.
    if (status != 200 && status != 304) {
      throw GitHubFailure.fromOutput(result.stderr as String);
    }
    String? header(String name) => RegExp(
      '^$name:\\s*(.+?)\\s*\$',
      caseSensitive: false,
      multiLine: true,
    ).firstMatch(output)?.group(1);
    final seconds = int.tryParse(header('X-Poll-Interval') ?? '') ?? 60;
    List<GitHubNotification>? unread;
    if (status == 200) {
      // The body follows the headers' blank line.
      final split = RegExp(r'\r?\n\r?\n').firstMatch(output);
      try {
        unread = parseNotifications(
          jsonDecode(split == null ? '' : output.substring(split.end)),
        );
      } on FormatException {
        unread = null;
      } on TypeError {
        unread = null;
      }
    }
    return (
      changed: status == 200,
      etag: header('ETag') ?? etag,
      wait: Duration(seconds: max(seconds, 60)),
      unread: unread,
    );
  }

  /// The comment (or issue) at [api], a notification's latest comment.
  Future<GitHubComment> comment(String api) => _api(
    api.replaceFirst(RegExp(r'^https://api\.github\.com/'), ''),
    (json) => (
      author:
          (json['user'] as Map<String, dynamic>?)?['login'] as String? ?? '',
      body: json['body'] as String? ?? '',
      url: Uri.parse(json['html_url'] as String),
    ),
  );

  /// Marks notification thread [id] as read on GitHub (github.com's
  /// inbox too).
  Future<void> markThreadRead(String id) =>
      _api('notifications/threads/$id', (_) {}, method: 'PATCH');

  /// The newest published (non-draft, non-prerelease) release.
  Future<GitHubRelease> latestRelease(String repository) => _api(
    'repos/$repository/releases/latest',
    (json) => (
      version: (json['tag_name'] as String).replaceFirst(RegExp('^v'), ''),
      tag: json['tag_name'] as String,
      url: Uri.parse(json['html_url'] as String),
    ),
  );

  /// Downloads [release]'s files matching [patterns] (e.g. `*.zip`) into
  /// [directory]. Through gh, not a browser, so macOS doesn't mark them as
  /// downloaded from the internet: an update installed from them opens
  /// without the "unidentified developer" warning.
  Future<void> downloadRelease(
    String repository,
    GitHubRelease release,
    String directory, {
    List<String> patterns = const ['*.zip', '*.sha256'],
  }) async {
    final cli = _findCli();
    final ProcessResult result;
    try {
      result = await Process.run(
        cli,
        [
          'release',
          'download',
          release.tag,
          '--repo',
          repository,
          for (final pattern in patterns) ...['--pattern', pattern],
          '--dir',
          directory,
          '--clobber',
        ],
        environment: const {'GH_PROMPT_DISABLED': '1'},
      ).timeout(const Duration(minutes: 5));
    } on ProcessException {
      throw const GitHubFailure(
        'Unable to start GitHub CLI (gh).',
        summary: 'GitHub CLI (gh) failed to start',
        problem: GitHubProblem.ghBroken,
      );
    } on TimeoutException {
      throw const GitHubFailure(
        'The download timed out. Please try again.',
        summary: 'Download timed out',
      );
    }
    if (result.exitCode != 0) {
      throw GitHubFailure.fromOutput(result.stderr as String);
    }
  }

  /// Downloads [release] and puts it in place of the running Polaris.app
  /// (see updater.dart); [relaunch] then starts it.
  Future<void> installRelease(GitHubRelease release) =>
      installPolarisRelease(this, release);

  /// Quits and opens the (just updated) Polaris.app again.
  Future<void> relaunch() => relaunchPolaris();

  /// Members of a GitHub team given as "org/team-slug", lowercase logins.
  Future<Set<String>> teamMembers(String team) {
    final match = RegExp(
      r'^([A-Za-z0-9_.-]+)/([A-Za-z0-9_.-]+)$',
    ).firstMatch(team.trim());
    if (match == null) {
      return Future.error(
        GitHubFailure(
          'Enter the team as organization/team, e.g. perfect-corp/qa.',
          summary: 'Invalid team "$team"',
        ),
      );
    }
    return _api(
      'orgs/${match.group(1)}/teams/${match.group(2)}/members',
      (pages) => {
        for (final page in pages as List)
          for (final user in page as List)
            (user['login'] as String).toLowerCase(),
      },
      paginate: true,
      fields: {'per_page': '100'},
    );
  }

  /// Makes [logins] the issue's only assignees; returns who GitHub actually
  /// assigned (it silently drops logins that can't be assigned, such as
  /// people without access to the repo).
  Future<List<String>> setAssignees(
    String repository,
    int number,
    List<String> logins,
  ) => _api(
    'repos/$repository/issues/$number',
    (json) => [
      for (final user in json['assignees'] as List) user['login'] as String,
    ],
    method: 'PATCH',
    arrays: {'assignees': logins},
  );

  /// Sets the issue's status (by name, e.g. "In progress"); returns the
  /// status GitHub reports after.
  Future<String?> setStatus(String repository, int number, String status) =>
      _api(
        'repos/$repository/issues/$number',
        (json) => json['status']?['name'] as String?,
        method: 'PATCH',
        apiVersion: '2026-03-10',
        fields: {'status': status},
      );

  Future<IssueSnapshot> openIssues(String repository) => _api(
    'repos/$repository/issues',
    (items) => IssueSnapshot.fromRepository(items as Iterable<dynamic>),
    paginate: true,
    apiVersion: '2026-03-10',
    timeout: const Duration(minutes: 3),
    jq: '''
      .[] | {
        number, title, state, created_at, updated_at, status,
        is_pull_request: has("pull_request"),
        user: (.user | {login, avatar_url}),
        assignees: [.assignees[] | {login, avatar_url}],
        labels: [.labels[] | {name, color}]
      }
    ''',
    fields: {
      'state': 'open',
      'sort': 'created',
      'direction': 'asc',
      'per_page': '100',
    },
  );

  Future<T> _api<T>(
    String endpoint,
    T Function(dynamic) parse, {
    String method = 'GET',
    Map<String, String> fields = const {},

    /// Array fields, sent as `key[]=value` for each value.
    Map<String, List<String>> arrays = const {},
    bool paginate = false,
    String? apiVersion,
    String? jq,
    Duration timeout = const Duration(seconds: 30),
  }) async {
    final cli = _findCli();
    final Process process;
    try {
      process = await Process.start(
        cli,
        [
          'api',
          '--hostname',
          'github.com',
          '--method',
          method,
          if (paginate) '--paginate',
          if (paginate && jq == null) '--slurp',
          if (jq != null) ...['--jq', jq],
          if (apiVersion != null) ...[
            '-H',
            'X-GitHub-Api-Version: $apiVersion',
          ],
          endpoint,
          for (final field in fields.entries) ...[
            '-f',
            '${field.key}=${field.value}',
          ],
          for (final MapEntry(:key, :value) in arrays.entries)
            for (final item in value) ...['-f', '$key[]=$item'],
        ],
        environment: const {'GH_PROMPT_DISABLED': '1'},
      );
    } on ProcessException {
      throw const GitHubFailure(
        'Unable to start GitHub CLI (gh).',
        summary: 'GitHub CLI (gh) failed to start',
        problem: GitHubProblem.ghBroken,
      );
    }

    // Drain both streams while waiting for the process to exit.
    final output = process.stdout.transform(utf8.decoder).join();
    final errors = process.stderr.transform(utf8.decoder).join();
    final List<Object> result;
    try {
      result = await Future.wait<Object>([
        process.exitCode,
        output,
        errors,
      ]).timeout(timeout);
    } on TimeoutException {
      process.kill(ProcessSignal.sigkill);
      throw const GitHubFailure(
        'GitHub request timed out. Please refresh.',
        summary: 'GitHub request timed out',
      );
    }

    if (result[0] != 0) {
      throw GitHubFailure.fromOutput(result[2] as String);
    }
    try {
      final body = result[1] as String;
      // No content: nothing to read (a PATCH's 205), or a --jq list with no
      // rows (a repo without open issues).
      if (body.trim().isEmpty) {
        return parse(jq == null ? null : const Iterable<Object?>.empty());
      }
      return parse(
        jq == null
            ? jsonDecode(body)
            : const LineSplitter()
                  .convert(body)
                  .where((line) => line.isNotEmpty)
                  .map(jsonDecode),
      );
    } on FormatException {
      throw _unreadable;
    } on TypeError {
      throw _unreadable;
    }
  }

  String _findCli() {
    final path = Platform.environment['PATH'] ?? '';
    final directories = [
      ...path.split(':').where((directory) => directory.startsWith('/')),
      '/opt/homebrew/bin',
      '/usr/local/bin',
      '/opt/local/bin',
      '/usr/bin',
    ];
    for (final directory in directories) {
      final gh = File('$directory/gh');
      if (gh.existsSync()) return gh.path;
    }
    throw const GitHubFailure(
      'Run brew install gh in Terminal, then sign in to GitHub.',
      summary: 'GitHub CLI (gh) not installed',
      problem: GitHubProblem.ghMissing,
    );
  }
}

const _unreadable = GitHubFailure(
  'GitHub returned unreadable data.',
  summary: 'Unreadable GitHub response',
);
