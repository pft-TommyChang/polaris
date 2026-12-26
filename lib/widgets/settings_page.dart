import 'package:flutter/material.dart';

import '../github_issues.dart';
import '../issue_monitor.dart';
import '../watch_store.dart';
import 'watch_editor.dart';

class SettingsPage extends StatefulWidget {
  const SettingsPage({
    super.key,
    required this.github,
    required this.monitor,
    required this.store,
  });

  final GitHubIssues github;
  final IssueMonitor monitor;
  final WatchStore store;

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  late Future<String> _login = widget.github.currentLogin();
  bool _saving = false;

  List<IssueWatch> get _watches => widget.monitor.watches.toList();

  Future<void> _edit([IssueWatch? editing]) async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (context) => WatchEditor(
          github: widget.github,
          editing: editing,
          onSave: (watch) async {
            final watches = _watches;
            if (watch != editing && watches.contains(watch)) {
              return 'This repo, assignee and status combination is already being watched.';
            }
            if (editing == null) {
              watches.add(watch);
            } else {
              watches[watches.indexOf(editing)] = watch;
            }
            return _save(watches);
          },
        ),
      ),
    );
  }

  Future<void> _delete(IssueWatch watch) async {
    final error = await _save(_watches..remove(watch));
    if (mounted && error != null) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(error)));
    }
  }

  Future<String?> _save(List<IssueWatch> watches) async {
    setState(() => _saving = true);
    try {
      await widget.store.save(watches);
      widget.monitor.replaceWatches(watches);
      return null;
    } on Exception {
      return 'Unable to save Polaris watch settings.';
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(title: const Text('Watch Settings')),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
          child: FilledButton.icon(
            onPressed: _saving ? null : _edit,
            icon: const Icon(Icons.add),
            label: const Text('Add Watch'),
          ),
        ),
      ),
      body: ListenableBuilder(
        listenable: widget.monitor,
        builder: (context, _) {
          final watches = _watches;
          return ListView(
            children: [
              FutureBuilder<String>(
                future: _login,
                builder: (context, snapshot) => ListTile(
                  leading: const Icon(Icons.account_circle_outlined),
                  title: Text(
                    snapshot.data == null
                        ? 'GitHub CLI'
                        : 'GitHub CLI · ${snapshot.data}',
                  ),
                  subtitle: Text(
                    snapshot.connectionState == ConnectionState.waiting
                        ? 'Checking GitHub account…'
                        : _accountMessage(snapshot),
                  ),
                  trailing: IconButton(
                    tooltip: 'Recheck GitHub sign-in',
                    icon: const Icon(Icons.refresh),
                    onPressed: () =>
                        setState(() => _login = widget.github.currentLogin()),
                  ),
                ),
              ),
              if (widget.store.loadWarning case final warning?)
                ListTile(
                  leading: Icon(
                    Icons.warning_amber_rounded,
                    color: scheme.error,
                  ),
                  title: Text(warning),
                ),
              const Divider(height: 1),
              if (watches.isEmpty)
                const ListTile(title: Text('No watches yet.')),
              for (final watch in watches)
                ListTile(
                  title: Tooltip(
                    message: watch.repository,
                    child: Text(
                      watch.repoName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  subtitle: Text(
                    watch.hasFilters
                        ? '${watch.assignee ?? 'All assignees'} · ${watch.statusLabel}'
                        : 'All open issues',
                  ),
                  onTap: _saving ? null : () => _edit(watch),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      IconButton(
                        tooltip: 'Edit watch',
                        icon: const Icon(Icons.edit_outlined),
                        onPressed: _saving ? null : () => _edit(watch),
                      ),
                      IconButton(
                        tooltip: 'Delete watch',
                        icon: const Icon(Icons.delete_outline),
                        onPressed: _saving ? null : () => _delete(watch),
                      ),
                    ],
                  ),
                ),
            ],
          );
        },
      ),
    );
  }

  String _accountMessage(AsyncSnapshot<String> snapshot) {
    return switch (snapshot.error) {
      GitHubFailure(:final message) => message,
      null => 'Using local gh sign-in',
      _ => 'Unable to verify GitHub sign-in.',
    };
  }
}
