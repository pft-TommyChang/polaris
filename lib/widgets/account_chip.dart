import 'package:flutter/material.dart';

import '../github_issues.dart';
import 'github_help.dart';

/// Last account loaded per GitHub client, so the toolbar and the Watches
/// page show it at once while it's rechecked.
final accountCache = Expando<GitHubUser>('account');

/// Reads the gh account and remembers it; forgets it once gh is signed out.
Future<GitHubUser> loadAccount(GitHubIssues github) =>
    github.currentUser().then(
      (user) => accountCache[github] = user,
      onError: (Object error, StackTrace stack) {
        if (error is! GitHubFailure || error.isAccountIssue) {
          accountCache[github] = null;
        }
        Error.throwWithStackTrace(error, stack);
      },
    );

/// The gh account's avatar in a fixed square, so nothing shifts when it
/// loads: a gray placeholder circle while loading, the plain account icon if
/// there is no avatar or it fails.
class AccountAvatar extends StatelessWidget {
  const AccountAvatar({
    super.key,
    required this.url,
    required this.loading,
    this.size = 32,
    this.color,
  });

  final String? url;
  final bool loading;
  final double size;

  /// Fallback icon color.
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final placeholder = DecoratedBox(
      key: const ValueKey('account-avatar-placeholder'),
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: Theme.of(context).colorScheme.surfaceContainerHighest,
      ),
    );
    final fallback = Icon(
      Icons.account_circle_outlined,
      size: size,
      color: color,
    );
    final url = this.url;
    return SizedBox.square(
      dimension: size,
      child: loading
          ? placeholder
          : url == null
          ? fallback
          : ClipOval(
              child: Image.network(
                url,
                key: const ValueKey('account-avatar'),
                width: size,
                height: size,
                fit: BoxFit.cover,
                errorBuilder: (_, _, _) => fallback,
                loadingBuilder: (_, child, progress) =>
                    progress == null ? child : placeholder,
              ),
            ),
    );
  }
}

/// Toolbar pill with the signed-in gh account (avatar + login). Signed out,
/// gh missing or no access: a "Sign in" pill that opens step-by-step help.
class AccountChip extends StatelessWidget {
  const AccountChip({
    super.key,
    required this.github,
    required this.account,
    required this.onCheckAgain,
    this.countFor,
    this.onOpen,
    this.onOpenProfile,
  });

  final GitHubIssues github;
  final Future<GitHubUser> account;

  /// From the help dialog: recheck the account (and refresh).
  final VoidCallback onCheckAgain;

  /// Issues assigned to a login, shown after the name like a tag count;
  /// null while nothing has loaded.
  final int? Function(String login)? countFor;

  /// Signed in: tapping opens that login's issues (on GitHub).
  final ValueChanged<String>? onOpen;

  /// Signed in: tapping the avatar opens that login's GitHub profile.
  final ValueChanged<String>? onOpenProfile;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return FutureBuilder<GitHubUser>(
      future: account,
      initialData: accountCache[github],
      builder: (context, snapshot) {
        final error = snapshot.error;
        final failure = error is GitHubFailure ? error : null;
        // A network hiccup keeps showing the last known account.
        final user =
            snapshot.data ??
            (failure != null && !failure.isAccountIssue
                ? accountCache[github]
                : null);
        final loading =
            snapshot.connectionState == ConnectionState.waiting && user == null;
        final signedOut = !loading && user == null;
        final label = switch ((user, failure?.problem)) {
          (final user?, _) => shortLogin(user.login),
          _ when loading => 'GitHub',
          (_, GitHubProblem.ghMissing) => 'Install gh',
          (_, GitHubProblem.network || GitHubProblem.rateLimit) => 'Offline',
          _ => 'Sign in',
        };
        final color = signedOut ? scheme.error : null;
        final count = user == null ? null : countFor?.call(user.login);
        final pill = Ink(
          decoration: ShapeDecoration(
            shape: StadiumBorder(
              side: BorderSide(
                color: signedOut ? scheme.error : scheme.outlineVariant,
              ),
            ),
          ),
          padding: EdgeInsets.fromLTRB(4, 3, count == null ? 10 : 5, 3),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              switch ((user, onOpenProfile)) {
                (final user?, final open?) => InkWell(
                  key: const ValueKey('account-avatar-button'),
                  customBorder: const CircleBorder(),
                  onTap: () => open(user.login),
                  child: AccountAvatar(
                    url: user.avatarUrl,
                    loading: false,
                    size: 20,
                  ),
                ),
                _ => AccountAvatar(
                  url: user?.avatarUrl,
                  loading: loading,
                  size: 20,
                  color: color,
                ),
              },
              const SizedBox(width: 6),
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontWeight: FontWeight.w600,
                    fontSize: 12,
                    color: loading ? scheme.onSurfaceVariant : color,
                  ),
                ),
              ),
              if (count != null) ...[
                const SizedBox(width: 5),
                // Same small counter as the tag pills.
                Container(
                  key: const ValueKey('account-count'),
                  padding: const EdgeInsets.symmetric(horizontal: 4.5),
                  decoration: BoxDecoration(
                    color: scheme.onSurface.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(
                    '$count',
                    style: const TextStyle(
                      fontSize: 10,
                      fontWeight: FontWeight.w400,
                      height: 1.4,
                    ),
                  ),
                ),
              ],
            ],
          ),
        );
        return Semantics(
          key: const ValueKey('account-chip'),
          label: user == null
              ? null
              : 'Signed in as ${user.login}'
                    '${count == null ? '' : ', $count assigned'}',
          child: user != null && onOpen != null
              ? InkWell(
                  customBorder: const StadiumBorder(),
                  onTap: () => onOpen!(user.login),
                  child: pill,
                )
              : signedOut
              ? InkWell(
                  customBorder: const StadiumBorder(),
                  onTap: () => showGitHubHelp(
                    context,
                    failure:
                        failure ??
                        const GitHubFailure(
                          'Unable to verify GitHub sign-in.',
                          problem: GitHubProblem.signedOut,
                        ),
                    github: github,
                    onCheckAgain: onCheckAgain,
                  ),
                  child: pill,
                )
              : pill,
        );
      },
    );
  }
}
