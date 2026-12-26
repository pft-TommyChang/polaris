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
              return '這組 repo、assignee 和 status 已經在監控清單中。';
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
      return '無法儲存 Polaris 的監控設定。';
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        title: const Text('監控設定'),
        actions: [
          TextButton.icon(
            onPressed: _saving ? null : _edit,
            icon: const Icon(Icons.add),
            label: const Text('新增監控'),
          ),
          const SizedBox(width: 12),
        ],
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
                        ? '正在確認 GitHub 帳號…'
                        : _accountMessage(snapshot),
                  ),
                  trailing: IconButton(
                    tooltip: '重新確認 GitHub 登入',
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
              if (watches.isEmpty) const ListTile(title: Text('目前沒有監控項目。')),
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
                        ? '${watch.assignee ?? '全部 assignee'} · ${watch.statusLabel}'
                        : '全部 open issues',
                  ),
                  onTap: _saving ? null : () => _edit(watch),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      IconButton(
                        tooltip: '修改監控',
                        icon: const Icon(Icons.edit_outlined),
                        onPressed: _saving ? null : () => _edit(watch),
                      ),
                      IconButton(
                        tooltip: '刪除監控',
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
      null => '沿用本機 gh 的登入',
      _ => '無法確認 GitHub 登入。',
    };
  }
}
