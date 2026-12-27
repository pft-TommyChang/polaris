import 'package:flutter/material.dart';

import '../github_issues.dart';
import '../issue_monitor.dart';
import '../watch_store.dart';
import 'github_help.dart';
import 'watch_editor.dart';
import 'toast.dart';

/// The watch list: add, edit and delete watches (Settings → Watches).
class WatchesPage extends StatefulWidget {
  const WatchesPage({
    super.key,
    required this.github,
    required this.monitor,
    required this.store,
  });

  final GitHubIssues github;
  final IssueMonitor monitor;
  final WatchStore store;

  @override
  State<WatchesPage> createState() => _WatchesPageState();
}

class _WatchesPageState extends State<WatchesPage> {
  late Future<GitHubUser> _user = _loadUser();

  /// Rechecks the account, remembering it so the next visit to this page
  /// shows it right away instead of a loading row.
  Future<GitHubUser> _loadUser() => widget.github.currentUser().then(
    (user) => _accountCache[widget.github] = user,
  );
  bool _saving = false;

  List<IssueWatch> get _watches => widget.monitor.watches.toList();

  Future<void> _edit([IssueWatch? editing]) async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (context) => WatchEditor(
          github: widget.github,
          editing: editing,
          defaultOwner: usualOwner(widget.monitor.watches),
          onSave: (watch) async {
            final watches = _watches;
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
    if (mounted && error != null) showToast(context, error);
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
      appBar: AppBar(title: const Text('Watches')),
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
          // Less room right of the compact edit / delete buttons.
          return ListTileTheme(
            contentPadding: const EdgeInsetsDirectional.only(start: 16, end: 6),
            child: ListView(
              children: [
                FutureBuilder<GitHubUser>(
                  future: _user,
                  // Last known account while the recheck runs.
                  initialData: _accountCache[widget.github],
                  builder: (context, snapshot) => ListTile(
                    key: const ValueKey('account-row'),
                    // Signed out or gh missing: tap for step-by-step help.
                    onTap: switch (snapshot.error) {
                      final GitHubFailure failure => () => showGitHubHelp(
                        context,
                        failure: failure,
                        github: widget.github,
                        onCheckAgain: () => setState(() => _user = _loadUser()),
                      ),
                      _ => null,
                    },
                    leading: _Avatar(
                      url: snapshot.data?.avatarUrl,
                      loading:
                          snapshot.connectionState == ConnectionState.waiting &&
                          !snapshot.hasData,
                    ),
                    title: Text(snapshot.data?.login ?? 'GitHub CLI'),
                    subtitle: Text(
                      snapshot.connectionState == ConnectionState.waiting &&
                              !snapshot.hasData
                          ? 'Checking GitHub account…'
                          : _accountMessage(snapshot),
                    ),
                    trailing: IconButton(
                      visualDensity: VisualDensity.compact,
                      tooltip: 'Recheck GitHub sign-in',
                      icon: const Icon(Icons.refresh),
                      onPressed: () => setState(() => _user = _loadUser()),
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
                      watch.labelsLabel,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                    onTap: _saving ? null : () => _edit(watch),
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        IconButton(
                          visualDensity: VisualDensity.compact,
                          tooltip: 'Edit watch',
                          icon: const Icon(Icons.edit_outlined),
                          onPressed: _saving ? null : () => _edit(watch),
                        ),
                        IconButton(
                          visualDensity: VisualDensity.compact,
                          tooltip: 'Delete watch',
                          icon: const Icon(Icons.delete_outline),
                          onPressed: _saving ? null : () => _delete(watch),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          );
        },
      ),
    );
  }

  String _accountMessage(AsyncSnapshot<GitHubUser> snapshot) {
    return switch (snapshot.error) {
      GitHubFailure(:final message) => message,
      null => 'Using local gh sign-in',
      _ => 'Unable to verify GitHub sign-in.',
    };
  }
}

/// Last account loaded per GitHub client, for the next visit to the page.
final _accountCache = Expando<GitHubUser>('account');

/// The gh account's avatar in a fixed 32 px slot, so the row doesn't shift
/// when it loads: a gray placeholder circle while loading, the plain
/// account icon if there is no avatar or it fails.
class _Avatar extends StatelessWidget {
  const _Avatar({required this.url, required this.loading});

  static const size = 32.0;

  final String? url;
  final bool loading;

  @override
  Widget build(BuildContext context) {
    final placeholder = DecoratedBox(
      key: const ValueKey('account-avatar-placeholder'),
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: Theme.of(context).colorScheme.surfaceContainerHighest,
      ),
    );
    const fallback = Icon(Icons.account_circle_outlined, size: size);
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

/// The owner most watches belong to (e.g. "perfect-corp"), to prefill the
/// repo search; the default watch's owner when there are none.
String usualOwner(List<IssueWatch> watches) {
  final counts = <String, int>{};
  for (final watch in watches) {
    counts.update(
      watch.repository.split('/').first,
      (count) => count + 1,
      ifAbsent: () => 1,
    );
  }
  if (counts.isEmpty) return defaultRepository.split('/').first;
  return counts.entries
      .reduce((best, entry) => entry.value > best.value ? entry : best)
      .key;
}

/// Opens Add Watch straight away (the bottom bar's +); the new watch goes
/// to the end of the list.
Future<void> openAddWatch(
  BuildContext context, {
  required GitHubIssues github,
  required IssueMonitor monitor,
  required WatchStore store,
}) => Navigator.of(context).push<void>(
  MaterialPageRoute(
    builder: (context) => WatchEditor(
      github: github,
      editing: null,
      defaultOwner: usualOwner(monitor.watches),
      onSave: (watch) async {
        final watches = [...monitor.watches, watch];
        try {
          await store.save(watches);
          monitor.replaceWatches(watches);
          return null;
        } on Exception {
          return 'Unable to save Polaris watch settings.';
        }
      },
    ),
  ),
);
