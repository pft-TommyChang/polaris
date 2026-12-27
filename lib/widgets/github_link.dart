import 'package:flutter/material.dart';

import '../github_issues.dart';
import 'toast.dart';

Future<void> openGitHubLink(
  BuildContext context,
  GitHubIssues github,
  Uri url,
) async {
  final opened = await github.openInBrowser(url);
  if (!opened && context.mounted) {
    showToast(context, 'Unable to open GitHub in the browser.');
  }
}
