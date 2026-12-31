import 'package:flutter/material.dart';

import '../github_issues.dart';
import '../issue_monitor.dart';
import '../role_teams.dart';
import '../view_settings.dart';
import 'account_chip.dart';
import 'filter_bar.dart';
import 'github_link.dart';
import 'label_pill.dart';
import 'status_style.dart';
import 'toast.dart';

/// A card's issues whose status and assignees' team don't match
/// ([GitHubIssue.assigneeMismatch]): In review but not with QA (back to its
/// QA creator, or RD taken off), or Todo but with QA (QA taken off). Each
/// one with a fix has a checkbox (all checked at first); Fix assignees
/// changes the checked ones on GitHub. Ones without a fix only open on
/// GitHub.
class AssigneeCheckPage extends StatefulWidget {
  const AssigneeCheckPage({
    super.key,
    required this.monitor,
    required this.github,
    required this.roleTeams,
    required this.watch,
  });

  final IssueMonitor monitor;
  final GitHubIssues github;

  /// Who counts as QA and RD (Setting → Teams).
  final RoleTeams roleTeams;

  /// The card: its repo, narrowed to its tags.
  final IssueWatch watch;

  @override
  State<AssigneeCheckPage> createState() => _AssigneeCheckPageState();
}

class _AssigneeCheckPageState extends State<AssigneeCheckPage> {
  /// Unchecked issue numbers; every other fixable one (new arrivals too) is
  /// checked.
  final _unchecked = <int>{};

  /// Issue numbers being fixed right now.
  final _working = <int>{};

  /// Why an issue couldn't be fixed, by number; cleared on retry.
  final _failed = <int, String>{};

  /// The People row: current assignees whose issues are shown (`''` =
  /// unassigned); null = everyone. Fix assignees only touches shown ones.
  Set<String>? _people;

  bool _shown(GitHubIssue issue) => switch (_people) {
    null => true,
    final people =>
      issue.assignees.isEmpty
          ? people.contains('')
          : issue.assignees.any(people.contains),
  };

  /// What's off with [issue]; null: not in the list.
  AssigneeMismatch? _mismatch(GitHubIssue issue) => issue.assigneeMismatch(
    qa: widget.roleTeams.members(TeamRole.qa),
    rd: widget.roleTeams.members(TeamRole.rd),
  );

  List<GitHubIssue> get _issues => [
    for (final issue
        in widget.monitor.cardFor(widget.watch).snapshot?.issues ??
            const <GitHubIssue>[])
      if (_mismatch(issue) != null) issue,
  ]..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));

  bool _fixable(GitHubIssue issue) => _mismatch(issue)?.fix != null;

  Future<void> _fix(List<GitHubIssue> issues) async {
    final toast = toaster(context);
    final targets = {
      for (final issue in issues) issue.number: _mismatch(issue)!.fix!,
    };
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
      final target = targets[issue.number]!;
      String? failure;
      try {
        final assigned = await widget.github.setAssignees(
          widget.watch.repository,
          issue.number,
          target,
        );
        final now = {for (final login in assigned) login.toLowerCase()};
        final missing = target.where((l) => !now.contains(l.toLowerCase()));
        final left = issue.assignees.where(
          (login) =>
              !target.any((t) => t.toLowerCase() == login.toLowerCase()) &&
              now.contains(login.toLowerCase()),
        );
        if (missing.isNotEmpty) {
          failure =
              "GitHub couldn't assign ${missing.join(', ')} "
              '(no access to the repo?)';
        } else if (left.isNotEmpty) {
          failure = "GitHub didn't take ${left.join(', ')} off";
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
          ? 'Fixed assignees on ${plural(done, 'issue')}'
          : 'Fixed $done, ${plural(failed, 'issue')} failed',
    );
    // Fixed issues leave the list once GitHub reports them.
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
        final fixable = issues.where(_fixable).toList();
        final checked = [
          for (final issue in fixable)
            if (!_unchecked.contains(issue.number)) issue,
        ];
        final busy = _working.isNotEmpty;
        final teams = widget.roleTeams;
        final qaError = teams.error(TeamRole.qa);
        final loaded =
            widget.monitor.cardFor(widget.watch).snapshot != null &&
            teams.members(TeamRole.qa) != null;
        return Scaffold(
          appBar: AppBar(title: const Text('Assignee check')),
          body: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
                child: Text(
                  "${widget.watch.repoName} · Status doesn't match the "
                  "assignee's team",
                  style: TextStyle(color: scheme.onSurfaceVariant),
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
                      Tooltip(
                        message: 'Check every issue that can be fixed',
                        child: TextButton(
                          key: const ValueKey('assignee-check-all'),
                          style: _smallButton,
                          onPressed: busy || checked.length == fixable.length
                              ? null
                              : () => setState(
                                  () => _unchecked.removeAll(
                                    fixable.map((issue) => issue.number),
                                  ),
                                ),
                          child: const Text('All'),
                        ),
                      ),
                      Tooltip(
                        message: 'Uncheck every issue',
                        child: TextButton(
                          key: const ValueKey('assignee-check-none'),
                          style: _smallButton,
                          onPressed: busy || checked.isEmpty
                              ? null
                              : () => setState(
                                  () => _unchecked.addAll(
                                    fixable.map((issue) => issue.number),
                                  ),
                                ),
                          child: const Text('None'),
                        ),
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
                          "Every issue's status matches its assignees.",
                          style: TextStyle(color: scheme.onSurfaceVariant),
                        ),
                      )
                    : ListView.separated(
                        itemCount: issues.length,
                        separatorBuilder: (_, _) => const Divider(height: 1),
                        itemBuilder: (context, index) => _IssueTile(
                          issue: issues[index],
                          mismatch: _mismatch(issues[index])!,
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
                child: Tooltip(
                  message:
                      'Change the checked issues\' assignees on GitHub to '
                      'the ones after →',
                  child: FilledButton.icon(
                    key: const ValueKey('assignee-check-fix'),
                    onPressed: busy || checked.isEmpty
                        ? null
                        : () => _fix(checked),
                    icon: busy
                        ? const SizedBox.square(
                            dimension: 14,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.auto_fix_high, size: 18),
                    label: Text(
                      busy ? 'Fixing…' : 'Fix assignees (${checked.length})',
                    ),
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
    required this.mismatch,
    required this.checked,
    required this.working,
    required this.failure,
    required this.enabled,
    required this.onChanged,
    required this.onOpen,
  });

  final GitHubIssue issue;

  /// What's off, and its assignees after Fix assignees.
  final AssigneeMismatch mismatch;
  final bool checked;
  final bool working;
  final String? failure;
  final bool enabled;
  final ValueChanged<bool> onChanged;
  final VoidCallback onOpen;

  /// Why it's listed, and what Fix assignees does about it.
  String get _reason => switch (mismatch.kind) {
    MismatchKind.noQaInReview => 'No QA assigned to verify · back to creator',
    MismatchKind.rdInReview => 'RD still assigned · take RD off',
    MismatchKind.qaInTodo when mismatch.fix == null =>
      'Only QA assigned · assign RD on GitHub',
    MismatchKind.qaInTodo => 'QA assigned · take QA off',
  };

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final muted = TextStyle(color: scheme.onSurfaceVariant, fontSize: 12);
    final fix = mismatch.fix;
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
    // Tight checkbox, open icon and gaps so the title shows more text.
    return ListTileTheme.merge(
      horizontalTitleGap: 4,
      minLeadingWidth: 0,
      child: CheckboxListTile(
        key: ValueKey('assignee-check-issue-${issue.number}'),
        // No fix: nothing to check (it only opens on GitHub).
        value: fix != null && checked,
        onChanged: enabled && fix != null
            ? (on) => onChanged(on ?? false)
            : null,
        controlAffinity: ListTileControlAffinity.leading,
        dense: true,
        contentPadding: const EdgeInsets.only(left: 4, right: 10),
        visualDensity: const VisualDensity(horizontal: -4),
        materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
        checkboxScaleFactor: 0.85,
        title: Text(
          '#${issue.number} ${issue.title}',
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
        ),
        subtitle: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const SizedBox(height: 4),
            // Its project status, like Open Issues' Status pills, then why
            // it doesn't match.
            Wrap(
              spacing: 6,
              runSpacing: 2,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                LabelPill(
                  key: ValueKey('assignee-check-status-${issue.number}'),
                  name: switch (issue.status) {
                    final status? when status.isNotEmpty => status,
                    _ => 'No status',
                  },
                  hex: (issue.status ?? '').statusHex,
                  dark: dark,
                  fontSize: 11,
                  leading: GitHubStatusIcon(
                    status: issue.status,
                    size: 12,
                    color: LabelPill.foregroundFor(
                      (issue.status ?? '').statusHex,
                      dark: dark,
                    ),
                  ),
                ),
                Text(
                  _reason,
                  key: ValueKey('assignee-check-reason-${issue.number}'),
                  style: muted,
                ),
              ],
            ),
            const SizedBox(height: 4),
            // Current assignees → after (the creator, or the others with RD
            // or QA taken off); just the current ones when there's no fix.
            Wrap(
              spacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                if (issue.assignees.isEmpty)
                  Text('Unassigned', style: muted)
                else
                  for (final login in issue.assignees)
                    person(login, issue.assigneeAvatars[login]),
                if (fix != null) ...[
                  Icon(Icons.arrow_forward, size: 12, color: scheme.primary),
                  for (final login in fix)
                    person(
                      login,
                      issue.assigneeAvatars[login] ??
                          (login == issue.author ? issue.authorAvatar : null),
                    ),
                ],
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
                icon: const Icon(Icons.open_in_new, size: 14),
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints.tightFor(
                  width: 28,
                  height: 28,
                ),
                visualDensity: VisualDensity.compact,
                onPressed: onOpen,
              ),
      ),
    );
  }
}
