import 'package:flutter_test/flutter_test.dart';
import 'package:polaris/github_issues.dart';
import 'package:polaris/my_work.dart';
import 'package:polaris/view_settings.dart';

void main() {
  test('parseNotifications reads unread threads and their web addresses', () {
    final threads = parseNotifications([
      {
        'id': '11',
        'unread': true,
        'reason': 'mention',
        'updated_at': '2026-12-30T10:00:00Z',
        'repository': {'full_name': 'example/first'},
        'subject': {
          'title': 'Crash on launch',
          'type': 'PullRequest',
          'url': 'https://api.github.com/repos/example/first/pulls/7',
          'latest_comment_url':
              'https://api.github.com/repos/example/first/issues/comments/9',
        },
      },
      {
        'id': 12,
        'unread': false,
        'reason': 'mention',
        'repository': {'full_name': 'example/first'},
        'subject': {'title': 'Read already'},
      },
      {
        'id': 13,
        'reason': 'team_mention',
        'repository': {'full_name': 'example/second'},
        'subject': {'title': 'A discussion', 'type': 'Discussion'},
      },
    ]);
    expect([for (final t in threads) t.id], ['11', '13']);
    expect(
      threads.first.url.toString(),
      'https://github.com/example/first/pull/7',
    );
    expect(threads.first.updatedAt, DateTime.utc(2026, 12, 30, 10));
    expect(threads.last.url.toString(), 'https://github.com/example/second');
    expect(parseNotifications('nope'), isEmpty);
  });

  test('webUrlOf maps issues and PRs to github.com', () {
    expect(
      webUrlOf('https://api.github.com/repos/o/r/issues/3', 'o/r').toString(),
      'https://github.com/o/r/issues/3',
    );
    expect(webUrlOf(null, 'o/r').toString(), 'https://github.com/o/r');
  });

  test('a mention notifies only when the latest comment @s me', () {
    GitHubNotification thread(String reason) => (
      id: '1',
      reason: reason,
      title: 't',
      repository: 'o/r',
      type: 'Issue',
      url: Uri.parse('https://github.com/o/r/issues/1'),
      latestComment: null,
      updatedAt: DateTime.utc(2026),
    );
    GitHubComment says(String body) =>
        (author: 'a', body: body, url: Uri.parse('https://github.com'));
    expect(Mention(thread('mention')).mentions('me'), isTrue);
    expect(Mention(thread('mention'), says('hi @Me!')).mentions('me'), isTrue);
    expect(Mention(thread('mention'), says('@me-too')).mentions('me'), isFalse);
    expect(Mention(thread('mention'), says('thanks')).mentions('me'), isFalse);
    expect(Mention(thread('team_mention'), says('x')).mentions('me'), isTrue);
    expect(Mention(thread('mention')).place, 'r #1');
  });

  test('settings saved before Mentions existed turn them on', () {
    final old = ViewSettings.fromJson({
      'notify': ['assignedIssues'],
      // The old separate Badge setting: ignored, the badge follows notify.
      'badge': <String>[],
      'badgeOn': false,
    });
    expect(old.notify, {NotifyKind.assignedIssues, NotifyKind.mentions});
    expect(old.badge, {NotifyKind.assignedIssues, NotifyKind.mentions});
    expect(old.teamMentions, isFalse);
    final off = ViewSettings.fromJson(old.copyWith(notify: {}).toJson());
    expect(off.notify, isEmpty);
    expect(off.badge, isEmpty);
    // The main switch off: no badge either.
    expect(old.copyWith(notificationsOn: false).badge, isEmpty);
  });

  test('Menu Bar: Mentions on and My PRs off by default; saved', () {
    expect(ViewSettings.fromJson(const {}).menuBarMentions, isTrue);
    expect(const ViewSettings().menuBar, {
      WorkKind.assignedIssues,
      WorkKind.actionPrs,
    });
    final off = const ViewSettings().copyWith(menuBarMentions: false);
    expect(ViewSettings.fromJson(off.toJson()).menuBarMentions, isFalse);
    expect(off, isNot(const ViewSettings()));
  });
}
