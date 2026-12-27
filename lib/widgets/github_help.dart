import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../github_issues.dart';
import 'toast.dart';

/// One help step: what to do, plus an optional Terminal command to copy.
typedef HelpStep = ({String text, String? command});

/// Title and steps for fixing [problem].
({String title, List<HelpStep> steps}) helpFor(GitHubProblem problem) {
  const signIn = <HelpStep>[
    (text: 'Open Terminal and run:', command: 'gh auth login'),
    (
      text:
          'Answer the questions: GitHub.com → HTTPS → Yes → '
          'Login with a web browser.',
      command: null,
    ),
    (
      text:
          'Copy the one-time code, press Enter, and approve in the browser. '
          'If your organization asks for SSO, click Authorize.',
      command: null,
    ),
  ];
  return switch (problem) {
    GitHubProblem.signedOut => (
      title: 'Sign in to GitHub CLI',
      steps: [
        ...signIn,
        (
          text: 'Polaris notices the sign-in and refreshes on its own.',
          command: null,
        ),
      ],
    ),
    GitHubProblem.ghMissing => (
      title: 'Install GitHub CLI',
      steps: [
        (
          text:
              'Polaris reads issues through the GitHub CLI (gh). '
              'Install it with Homebrew (from brew.sh if you don\'t have it):',
          command: 'brew install gh',
        ),
        ...signIn,
        (text: 'Polaris notices gh and refreshes on its own.', command: null),
      ],
    ),
    GitHubProblem.ghBroken => (
      title: 'GitHub CLI didn\'t start',
      steps: [
        (text: 'Check that gh runs in Terminal:', command: 'gh --version'),
        (text: 'If it doesn\'t, reinstall it:', command: 'brew reinstall gh'),
        (text: 'Then sign in again if asked:', command: 'gh auth login'),
      ],
    ),
    GitHubProblem.sso => (
      title: 'Authorize SSO for your organization',
      steps: [
        (
          text:
              'Your organization uses single sign-on. Re-run the sign-in and '
              'click Authorize next to the organization in the browser:',
          command: 'gh auth refresh -h github.com',
        ),
        (
          text:
              'Using a personal access token instead? Open '
              'github.com/settings/tokens → Configure SSO → Authorize.',
          command: null,
        ),
        (text: 'Then press Check again.', command: null),
      ],
    ),
    GitHubProblem.noAccess => (
      title: 'No access to this repo',
      steps: [
        (
          text: 'See which account gh is signed in with:',
          command: 'gh auth status',
        ),
        (
          text:
              'Make sure the repo name is right and this account can read it; '
              'ask a repo admin for access if not.',
          command: null,
        ),
        (
          text: 'Signed in with the wrong account? Switch with:',
          command: 'gh auth login',
        ),
      ],
    ),
    GitHubProblem.rateLimit => (
      title: 'GitHub rate limit reached',
      steps: [
        (
          text:
              'GitHub is limiting requests for a while. Polaris tries again '
              'at the next refresh; nothing to do.',
          command: null,
        ),
      ],
    ),
    GitHubProblem.network => (
      title: 'Can\'t reach GitHub',
      steps: [
        (
          text:
              'Check the network or VPN. Polaris retries on its own and at '
              'the next refresh.',
          command: null,
        ),
      ],
    ),
  };
}

/// Explains [failure] step by step, with commands to copy, Open Terminal,
/// and Check again ([onCheckAgain]).
Future<void> showGitHubHelp(
  BuildContext context, {
  required GitHubFailure failure,
  required GitHubIssues github,
  required VoidCallback onCheckAgain,
}) {
  final help = helpFor(failure.problem);
  final usesTerminal = help.steps.any((step) => step.command != null);
  return showDialog<void>(
    context: context,
    builder: (context) {
      final theme = Theme.of(context);
      return AlertDialog(
        key: const ValueKey('github-help'),
        title: Text(help.title),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                failure.message,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 12),
              for (final (index, step) in help.steps.indexed)
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      SizedBox(
                        width: 20,
                        child: Text(
                          '${index + 1}.',
                          style: const TextStyle(fontWeight: FontWeight.w600),
                        ),
                      ),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(step.text),
                            if (step.command case final command?)
                              _CommandRow(command: command),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
        actions: [
          if (usesTerminal)
            TextButton(
              key: const ValueKey('help-open-terminal'),
              onPressed: () async {
                if (!await github.openTerminal() && context.mounted) {
                  showToast(context, 'Unable to open Terminal.');
                }
              },
              child: const Text('Open Terminal'),
            ),
          TextButton(
            key: const ValueKey('help-check-again'),
            onPressed: () {
              Navigator.of(context).pop();
              onCheckAgain();
            },
            child: const Text('Check again'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Close'),
          ),
        ],
      );
    },
  );
}

/// A command in monospace with a Copy button.
class _CommandRow extends StatelessWidget {
  const _CommandRow({required this.command});

  final String command;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      margin: const EdgeInsets.only(top: 6),
      padding: const EdgeInsets.fromLTRB(10, 2, 2, 2),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(6),
      ),
      child: Row(
        children: [
          Expanded(
            child: SelectableText(
              command,
              style: const TextStyle(fontFamily: 'Menlo', fontSize: 12),
            ),
          ),
          TextButton.icon(
            key: ValueKey('copy-$command'),
            style: const ButtonStyle(
              visualDensity: VisualDensity.compact,
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            ),
            onPressed: () async {
              await Clipboard.setData(ClipboardData(text: command));
              if (context.mounted) showToast(context, 'Copied $command');
            },
            icon: const Icon(Icons.copy, size: 14),
            label: const Text('Copy'),
          ),
        ],
      ),
    );
  }
}
