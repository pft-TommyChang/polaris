import 'package:flutter/material.dart';

import '../github_issues.dart';

Future<void> openGitHubLink(
  BuildContext context,
  GitHubIssues github,
  Uri url,
) async {
  final opened = await github.openInBrowser(url);
  if (!opened && context.mounted) {
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Unable to open GitHub in the browser.')),
    );
  }
}
