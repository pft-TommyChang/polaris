import 'package:flutter/material.dart';

import '../github_issues.dart';
import '../issue_monitor.dart';
import '../role_teams.dart';
import '../view_settings.dart';
import 'account_chip.dart';
import 'filter_bar.dart';
import 'github_link.dart';
import 'toast.dart';

/// A card's In review issues opened by QA but assigned to nobody from QA,
/// each with a checkbox (all checked at first); Batch re-assign hands the
/// checked ones back to their creators on GitHub.
class ReassignPage extends StatefulWidget {
  const ReassignPage({
    super.key,
    required this.monitor,
    required this.github,
    required this.roleTeams,
    required this.watch,
  });

  final IssueMonitor monitor;
  final GitHubIssues github;

  /// Who counts as QA (Setting → Teams → QA).
  final RoleTeams roleTeams;

  /// The card: its repo, narrowed to its tags.
  final IssueWatch watch;

  @override
  State<ReassignPage> createState() => _ReassignPageState();
}

class _ReassignPageState extends State<ReassignPage> {
  /// Unchecked issue numbers; everything else (new arrivals too) is checked.
  final _unchecked = <int>{};

  /// Issue numbers being re-assigned right now.
  final _working = <int>{};

  /// Why an issue couldn't be re-assigned, by number; cleared on retry.
  final _failed = <int, String>{};

  /// The People row: current assignees whose issues are shown (`''` =
  /// unassigned); null = everyone. Batch re-assign only touches shown ones.
  Set<String>? _people;

  bool _shown(GitHubIssue issue) => switch (_people) {
    null => true,
    final people =>
      issue.assignees.isEmpty
          ? people.contains('')
          : issue.assignees.any(people.contains),
  };

  List<GitHubIssue> get _issues =>
      switch (widget.roleTeams.members(TeamRole.qa)) {
        null => const [],
        final qa => [
          for (final issue
              in widget.monitor.cardFor(widget.watch).snapshot?.issues ??
                  const <GitHubIssue>[])
            if (issue.awaitsQaCreator(qa)) issue,
        ]..sort((a, b) => b.updatedAt.compareTo(a.updatedAt)),
      };

  Future<void> _reassign(List<GitHubIssue> issues) async {
    final toast = toaster(context);
    setState(() {
      _working.addAll(issues.map((issue) => issue.number));
      for (final issue in issues) {
        _failed.remove(issue.number);
      }
    });
    var done = 0;
    // One at a time: gentle on GitHub's rate limits, and each result shows
    // as it lands.
    for (final issue in issues) {
      final creator = issue.author!;
      String? failure;
      try {
        final assigned = await widget.github.setAssignees(
          widget.watch.repository,
          issue.number,
          [creator],
        );
        if (!assigned.any((a) => a.toLowerCase() == creator.toLowerCase())) {
          failure = "GitHub couldn't assign $creator (no access to the repo?)";
        }
      } on GitHubFailure catch (error) {
        failure = error.summary;
      }
      if (!mounted) return;
      setState(() {
        _working.remove(issue.number);
        if (failure == null) {
          done++;
        } else {
          _failed[issue.number] = failure;
        }
      });
    }
    final failed = issues.length - done;
    toast(
      failed == 0
          ? 'Re-assigned ${plural(done, 'issue')} to their creators'
          : 'Re-assigned $done, ${plural(failed, 'issue')} failed',
    );
    // Re-assigned issues leave the list once GitHub reports them.
    await widget.monitor.refresh();
  }

  /// All / None beside the People pills, about their size.
  static final _smallButton = TextButton.styleFrom(
    visualDensity: VisualDensity.compact,
    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
    minimumSize: const Size(0, 24),
    padding: const EdgeInsets.symmetric(horizontal: 6),
    textStyle: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600),
  );

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return ListenableBuilder(
      listenable: Listenable.merge([widget.monitor, widget.roleTeams]),
      builder: (context, _) {
        final all = _issues;
        final issues = all.where(_shown).toList();
        final checked = [
          for (final issue in issues)
            if (!_unchecked.contains(issue.number)) issue,
        ];
        final busy = _working.isNotEmpty;
        final teams = widget.roleTeams;
        final qaError = teams.error(TeamRole.qa);
        final loaded =
            widget.monitor.cardFor(widget.watch).snapshot != null &&
            teams.members(TeamRole.qa) != null;
        return Scaffold(
          appBar: AppBar(title: const Text('Batch re-assign')),
          body: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        '${widget.watch.repoName} · In review, assign to QA',
                        style: TextStyle(color: scheme.onSurfaceVariant),
                      ),
                    ),
                  ],
                ),
              ),
              // Who has them now, like Open Issues' People row.
              if (all.isNotEmpty)
                FilterBar(
                  palette: GitHubPalette.of(context),
                  icon: Icons.person_outline,
                  title: 'People',
                  keyName: 'person',
                  allNone: false,
                  showTitle: false,
                  // The list's own checkbox All / None, at the right end.
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      TextButton(
                        key: const ValueKey('reassign-all'),
                        style: _smallButton,
                        onPressed: busy || checked.length == issues.length
                            ? null
                            : () => setState(
                                () => _unchecked.removeAll(
                                  issues.map((issue) => issue.number),
                                ),
                              ),
                        child: const Text('All'),
                      ),
                      TextButton(
                        key: const ValueKey('reassign-none'),
                        style: _smallButton,
                        onPressed: busy || checked.isEmpty
                            ? null
                            : () => setState(
                                () => _unchecked.addAll(
                                  issues.map((issue) => issue.number),
                                ),
                              ),
                        child: const Text('None'),
                      ),
                    ],
                  ),
                  options: assigneeOptions(context, all),
                  selected: _people,
                  onChanged: (people) => setState(() => _people = people),
                ),
              const Divider(height: 1),
              Expanded(
                child: qaError != null
                    ? Center(
                        child: Padding(
                          padding: const EdgeInsets.all(24),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                qaError,
                                textAlign: TextAlign.center,
                                style: TextStyle(color: scheme.error),
                              ),
                              const SizedBox(height: 12),
                              OutlinedButton(
                                onPressed: () => teams.load(
                                  TeamRole.qa,
                                  teams.teamsOf(TeamRole.qa),
                                ),
                                child: const Text('Try again'),
                              ),
                            ],
                          ),
                        ),
                      )
                    : !loaded
                    ? const Center(child: Text('Loading issues…'))
                    : issues.isEmpty
                    ? Center(
                        child: Text(
                          'No In review issue waits for its QA creator.',
                          style: TextStyle(color: scheme.onSurfaceVariant),
                        ),
                      )
                    : ListView.separated(
                        itemCount: issues.length,
                        separatorBuilder: (_, _) => const Divider(height: 1),
                        itemBuilder: (context, index) => _IssueTile(
                          issue: issues[index],
                          checked: !_unchecked.contains(issues[index].number),
                          working: _working.contains(issues[index].number),
                          failure: _failed[issues[index].number],
                          enabled: !busy,
                          onChanged: (on) => setState(() {
                            final number = issues[index].number;
                            on
                                ? _unchecked.remove(number)
                                : _unchecked.add(number);
                          }),
                          onOpen: () => openGitHubLink(
                            context,
                            widget.github,
                            issues[index].urlFor(widget.watch.repository),
                          ),
                        ),
                      ),
              ),
              const Divider(height: 1),
              Padding(
                padding: const EdgeInsets.all(12),
                child: FilledButton.icon(
                  key: const ValueKey('reassign-batch'),
                  onPressed: busy || checked.isEmpty
                      ? null
                      : () => _reassign(checked),
                  icon: busy
                      ? const SizedBox.square(
                          dimension: 14,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.warning_amber_outlined, size: 18),
                  label: Text(
                    busy
                        ? 'Re-assigning…'
                        : 'Batch re-assign ${checked.length} to creator',
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _IssueTile extends StatelessWidget {
  const _IssueTile({
    required this.issue,
    required this.checked,
    required this.working,
    required this.failure,
    required this.enabled,
    required this.onChanged,
    required this.onOpen,
  });

  final GitHubIssue issue;
  final bool checked;
  final bool working;
  final String? failure;
  final bool enabled;
  final ValueChanged<bool> onChanged;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final muted = TextStyle(color: scheme.onSurfaceVariant, fontSize: 12);
    Widget person(String login, String? avatar) => Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        AccountAvatar(url: avatar, loading: false, size: 16),
        const SizedBox(width: 4),
        Flexible(
          child: Text(
            shortLogin(login),
            overflow: TextOverflow.ellipsis,
            style: muted,
          ),
        ),
      ],
    );
    return CheckboxListTile(
      key: ValueKey('reassign-issue-${issue.number}'),
      value: checked,
      onChanged: enabled ? (on) => onChanged(on ?? false) : null,
      controlAffinity: ListTileControlAffinity.leading,
      dense: true,
      title: Text(
        '#${issue.number} ${issue.title}',
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
      ),
      subtitle: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SizedBox(height: 2),
          // Current assignees → creator.
          Wrap(
            spacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              if (issue.assignees.isEmpty)
                Text('Unassigned', style: muted)
              else
                for (final login in issue.assignees)
                  person(login, issue.assigneeAvatars[login]),
              Icon(Icons.arrow_forward, size: 12, color: scheme.primary),
              person(issue.author!, issue.authorAvatar),
            ],
          ),
          if (failure case final failure?)
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Text(
                failure,
                style: TextStyle(color: scheme.error, fontSize: 12),
              ),
            ),
        ],
      ),
      secondary: working
          ? const SizedBox.square(
              dimension: 16,
              child: CircularProgressIndicator(strokeWidth: 2),
            )
          : IconButton(
              tooltip: 'Open on GitHub',
              icon: const Icon(Icons.open_in_new, size: 16),
              onPressed: onOpen,
            ),
    );
  }
}
