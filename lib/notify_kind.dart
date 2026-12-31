import 'work_kind.dart';

/// What can post a macOS notification (Setting → Notifications): the
/// personal red dots (a counter's icon) and the repo ones (a card's red
/// unassigned badge).
enum NotifyKind {
  /// A new issue assigned to me (Assigned Issues' red dot).
  assignedIssues(
    'Assigned Issues',
    description: 'A new issue is assigned to me',
    personal: true,
    work: WorkKind.assignedIssues,
  ),

  /// A new PR assigned to me or waiting for my review (Action Required's
  /// red dot).
  actionPrs(
    'Action Required',
    description: 'A PR is assigned to me or waits for my review',
    personal: true,
    work: WorkKind.actionPrs,
  ),

  /// Someone @mentions me: an unread mention in my GitHub notifications
  /// (the @ counter, shown only while there are some).
  mentions(
    'Mentions',
    description: 'Someone @mentions me in an issue or PR',
    personal: true,
  ),

  /// A new unassigned issue in a watched repo (a card's red badge).
  newIssues(
    'New Issues',
    description: 'A watched repo gets a new unassigned issue',
    personal: false,
  );

  const NotifyKind(
    this.title, {
    required this.description,
    required this.personal,
    this.work,
  });

  final String title;
  final String description;

  /// About me (personal) rather than a watched repo.
  final bool personal;

  /// The work counter whose red dot this follows, if any.
  final WorkKind? work;

  static NotifyKind? forWork(WorkKind work) =>
      values.where((kind) => kind.work == work).firstOrNull;
}

/// A notification's text for items with these [titles]: one per line, the
/// first three and then how many more.
String notificationBody(List<String> titles, {int shown = 3}) => [
  ...titles.take(shown),
  if (titles.length > shown) '+${titles.length - shown} more',
].join('\n');
