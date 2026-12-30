/// The three work counters (top bar, macOS menu bar), across every repo
/// the account can see (not only the watched ones).
enum WorkKind {
  /// Open issues assigned to me.
  assignedIssues(
    'Assigned Issues',
    menuTitle: 'Issues Assigned to Me',
    shortTitle: 'Assigned Issues',
    description: 'Open issues assigned to me',
    notifies: true,
  ),

  /// Open PRs assigned to me or waiting for my review.
  actionPrs(
    'Action Required PRs',
    menuTitle: 'PRs Needing My Action',
    shortTitle: 'Action Required',
    description: 'PRs assigned to me or waiting for my review',
    notifies: true,
  ),

  /// Open PRs I opened.
  createdPrs(
    'Created PRs',
    menuTitle: 'My Pull Requests',
    shortTitle: 'My PRs',
    description: 'Open PRs I created',
  );

  const WorkKind(
    this.title, {
    required this.menuTitle,
    required this.shortTitle,
    required this.description,
    this.notifies = false,
  });

  final String title;

  /// In the menu bar item's menu, said from the user's side.
  final String menuTitle;

  /// Setting → Menu Bar: a short name, with [description] below it.
  final String shortTitle;
  final String description;

  /// Shows a red dot while it has items not yet seen.
  final bool notifies;

  /// GitHub searches whose results add up to this kind.
  List<String> queries(String login) => switch (this) {
    assignedIssues => ['is:open is:issue archived:false assignee:$login'],
    actionPrs => [
      'is:open is:pr archived:false review-requested:$login',
      'is:open is:pr archived:false assignee:$login',
    ],
    createdPrs => ['is:open is:pr archived:false author:$login'],
  };

  /// The same items on github.com.
  Uri url(String login) => switch (this) {
    assignedIssues => Uri.https('github.com', '/issues', {
      'q': 'is:open is:issue archived:false assignee:$login',
    }),
    actionPrs => Uri.https('github.com', '/pulls', {
      'q':
          'is:open is:pr archived:false '
          '(review-requested:$login OR assignee:$login)',
    }),
    createdPrs => Uri.https('github.com', '/pulls', {
      'q': 'is:open is:pr archived:false author:$login',
    }),
  };
}
