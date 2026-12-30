import 'dart:async';

import 'package:flutter/material.dart';
import 'package:package_info_plus/package_info_plus.dart';

import '../github_issues.dart';
import '../updater.dart';
import '../view_settings.dart';
import 'github_link.dart';

/// Check for updates (Setting → About, or the menu bar item's menu): asks
/// GitHub for Polaris' latest release and says whether it's newer, with a
/// way to its release page either way, and Install update or Skip This
/// Version (saved in [settings]) when it is.
/// [onChecked] runs once GitHub has answered, before the dialog shows.
///
/// [automatic] (shortly after launch, then daily): shows nothing unless
/// there's a newer release that wasn't skipped — no "Up to date", no
/// errors.
Future<void> checkForUpdates(
  BuildContext context,
  GitHubIssues github, {
  required ValueNotifier<ViewSettings> settings,
  bool automatic = false,
  VoidCallback? onChecked,
}) async {
  String title;
  String message;
  Uri page = Uri.https('github.com', '/$polarisRepository/releases');
  var newer = false;
  GitHubRelease? release;
  try {
    final (current, latest) = await (
      PackageInfo.fromPlatform().then((info) => info.version),
      github.latestRelease(polarisRepository),
    ).wait;
    release = latest;
    page = latest.url;
    newer = compareVersions(latest.version, current) > 0;
    title = newer ? 'Polaris ${latest.version} is available' : 'Up to date';
    message = newer
        ? 'You have $current. Install it now: Polaris restarts with the '
              'new version, without the "unidentified developer" warning.'
        : 'Polaris $current is the latest version.';
  } on ParallelWaitError<(String?, GitHubRelease?), dynamic> catch (error) {
    title = "Couldn't check for updates";
    message = switch (error.errors) {
      (_, final GitHubFailure failure) => failure.summary,
      _ => 'Unknown error',
    };
  }
  onChecked?.call();
  if (automatic &&
      (!newer || release!.version == settings.value.skippedVersion)) {
    return;
  }
  if (!context.mounted) return;
  await showDialog<void>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: Text(title),
      content: Text(message),
      actions: [
        if (newer)
          TextButton(
            key: const ValueKey('update-skip'),
            onPressed: () {
              Navigator.pop(dialogContext);
              settings.value = settings.value.copyWith(
                skippedVersion: () => release!.version,
              );
            },
            child: const Text('Skip This Version'),
          ),
        TextButton(
          onPressed: () => Navigator.pop(dialogContext),
          child: Text(newer ? 'Later' : 'OK'),
        ),
        if (newer) ...[
          TextButton(
            key: const ValueKey('update-open-release'),
            onPressed: () {
              Navigator.pop(dialogContext);
              openGitHubLink(context, github, page);
            },
            child: const Text('Release notes'),
          ),
          FilledButton(
            key: const ValueKey('update-install'),
            onPressed: () {
              Navigator.pop(dialogContext);
              _installUpdate(context, github, release!);
            },
            child: const Text('Install update'),
          ),
        ] else
          FilledButton(
            key: const ValueKey('update-open-release'),
            onPressed: () {
              Navigator.pop(dialogContext);
              openGitHubLink(context, github, page);
            },
            child: const Text('Open releases'),
          ),
      ],
    ),
  );
}

/// Install update: downloads and swaps in [release] while a dialog says
/// so, then restarts Polaris. On failure, says why and offers the
/// release page instead.
Future<void> _installUpdate(
  BuildContext context,
  GitHubIssues github,
  GitHubRelease release,
) async {
  final navigator = Navigator.of(context);
  unawaited(
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) => PopScope(
        canPop: false,
        child: AlertDialog(
          key: const ValueKey('update-installing'),
          content: Row(
            children: [
              const SizedBox.square(
                dimension: 18,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
              const SizedBox(width: 16),
              Expanded(child: Text('Installing Polaris ${release.version}…')),
            ],
          ),
        ),
      ),
    ),
  );
  String? error;
  try {
    await github.installRelease(release);
  } on UpdateFailure catch (failure) {
    error = failure.message;
  } on GitHubFailure catch (failure) {
    error = failure.message;
  } on Exception catch (failure) {
    error = '$failure';
  }
  if (error == null) {
    // Normally doesn't return: Polaris quits and the new one opens.
    await github.relaunch();
    navigator.pop();
    return;
  }
  navigator.pop();
  if (!context.mounted) return;
  await showDialog<void>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: const Text("Couldn't install the update"),
      content: Text(error!),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(dialogContext),
          child: const Text('OK'),
        ),
        FilledButton(
          onPressed: () {
            Navigator.pop(dialogContext);
            openGitHubLink(context, github, release.url);
          },
          child: const Text('Open release page'),
        ),
      ],
    ),
  );
}
