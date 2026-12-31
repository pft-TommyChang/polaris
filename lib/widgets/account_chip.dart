import 'dart:math';

import 'package:flutter/material.dart';

import '../github_issues.dart';
import 'github_help.dart';
import 'wheel_scroll_row.dart';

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
    this.trailing,
    this.onOpenProfile,
  });

  final GitHubIssues github;
  final Future<GitHubUser> account;

  /// From the help dialog: recheck the account (and refresh).
  final VoidCallback onCheckAgain;

  /// Signed in: shown after the name, inside the pill (the work counters).
  final Widget Function(String login)? trailing;

  /// Signed in: tapping the pill opens that login's GitHub profile.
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
        final trailing = user == null ? null : this.trailing?.call(user.login);
        final pill = Ink(
          decoration: ShapeDecoration(
            shape: StadiumBorder(
              side: BorderSide(
                color: signedOut ? scheme.error : scheme.outlineVariant,
              ),
            ),
          ),
          padding: EdgeInsets.fromLTRB(4, 3, trailing == null ? 10 : 3, 3),
          child: LayoutBuilder(
            builder: (context, constraints) => Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                AccountAvatar(
                  url: user?.avatarUrl,
                  loading: loading,
                  size: 20,
                  color: color,
                ),
                Flexible(
                  child: _Name(
                    label,
                    // The login shows whole or not at all; status labels
                    // (Sign in, Offline…) ellipsize.
                    wholeOnly: user != null,
                    style: TextStyle(
                      fontWeight: FontWeight.w600,
                      fontSize: 12,
                      color: loading ? scheme.onSurfaceVariant : color,
                    ),
                  ),
                ),
                if (trailing != null) ...[
                  const SizedBox(width: 4),
                  // Never wider than the pill leaves (avatar, gap): in a very
                  // narrow window the counters scroll sideways instead of
                  // overflowing; the login hides first.
                  ConstrainedBox(
                    constraints: BoxConstraints(
                      maxWidth: max(0, constraints.maxWidth - 20 - 4),
                    ),
                    child: WheelScrollRow(child: trailing),
                  ),
                ],
              ],
            ),
          ),
        );
        return Semantics(
          key: const ValueKey('account-chip'),
          label: user == null ? null : 'Signed in as ${user.login}',
          child: user != null && onOpenProfile != null
              ? InkWell(
                  customBorder: const StadiumBorder(),
                  onTap: () => onOpenProfile!(user.login),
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

/// The pill's label after a 6 px gap. [wholeOnly]: hidden (gap too) when
/// it doesn't fit in full, instead of showing "Tom…".
class _Name extends StatelessWidget {
  const _Name(this.label, {required this.wholeOnly, required this.style});

  static const _gap = 6.0;

  final String label;
  final bool wholeOnly;
  final TextStyle style;

  @override
  Widget build(BuildContext context) {
    final text = Padding(
      padding: const EdgeInsets.only(left: _gap),
      child: Text(
        label,
        maxLines: 1,
        softWrap: false,
        overflow: TextOverflow.ellipsis,
        style: style,
      ),
    );
    if (!wholeOnly) return text;
    return LayoutBuilder(
      builder: (context, constraints) {
        final painter = TextPainter(
          text: TextSpan(
            text: label,
            style: DefaultTextStyle.of(context).style.merge(style),
          ),
          maxLines: 1,
          textDirection: Directionality.of(context),
          textScaler: MediaQuery.textScalerOf(context),
        )..layout();
        final width = painter.width + _gap;
        painter.dispose();
        return width <= constraints.maxWidth
            ? text
            : const SizedBox.shrink(key: ValueKey('account-name-hidden'));
      },
    );
  }
}
