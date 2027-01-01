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
/// can instead get its status changed, assignees kept; ones with both pick
/// one (assignees at first). Each has a checkbox (all checked at first);
/// Fix changes the checked ones on GitHub.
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

  /// Issues with both fixes switched to the status one.
  final _byStatus = <int>{};

  /// The People row: current assignees whose issues are shown (`''` =
  /// unassigned); null = everyone. Fix only touches shown ones.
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

  bool _fixable(GitHubIssue issue) => _mismatch(issue)?.fixable ?? false;

  /// Whether Fix changes [issue]'s status rather than its assignees.
  bool _usesStatus(GitHubIssue issue) => switch (_mismatch(issue)) {
    AssigneeMismatch(fix: null) => true,
    AssigneeMismatch(status: _?) => _byStatus.contains(issue.number),
    _ => false,
  };

  Future<void> _fix(List<GitHubIssue> issues) async {
    final toast = toaster(context);
    final targets = {
      for (final issue in issues)
        issue.number: _usesStatus(issue)
            ? (assignees: null, status: _mismatch(issue)!.status!)
            : (assignees: _mismatch(issue)!.fix!, status: null),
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
      final (:assignees, :status) = targets[issue.number]!;
      String? failure;
      try {
        if (status != null) {
          final after = await widget.github.setStatus(
            widget.watch.repository,
            issue.number,
            status,
          );
          if (after?.toLowerCase() != status.toLowerCase()) {
            failure = "GitHub didn't change the status to $status";
          }
        } else {
          failure = await _assign(issue, assignees!);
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
          ? 'Fixed ${plural(done, 'issue')}'
          : 'Fixed $done, ${plural(failed, 'issue')} failed',
    );
    // Fixed issues leave the list once GitHub reports them.
    await widget.monitor.refresh();
  }

  /// Makes [target] [issue]'s assignees; why not, when GitHub didn't.
  Future<String?> _assign(GitHubIssue issue, List<String> target) async {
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
      return "GitHub couldn't assign ${missing.join(', ')} "
          '(no access to the repo?)';
    }
    if (left.isNotEmpty) return "GitHub didn't take ${left.join(', ')} off";
    return null;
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
                          byStatus: _usesStatus(issues[index]),
                          enabled: !busy,
                          onChoice: (byStatus) => setState(() {
                            final number = issues[index].number;
                            byStatus
                                ? _byStatus.add(number)
                                : _byStatus.remove(number);
                          }),
                          onChanged: (on) => setState(() {
                            final number = issues[index].number;
                            on
                                ? _unchecked.remove(number)
                                : _unchecked.add(number);
                          }),
                          onFix: () => _fix([issues[index]]),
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
                      'Change the checked issues on GitHub: their assignees '
                      'or status to the ones after →',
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
                    label: Text(busy ? 'Fixing…' : 'Fix (${checked.length})'),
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
    required this.byStatus,
    required this.enabled,
    required this.onChanged,
    required this.onChoice,
    required this.onOpen,
    required this.onFix,
  });

  final GitHubIssue issue;

  /// What's off, and its assignees or status after Fix.
  final AssigneeMismatch mismatch;
  final bool checked;
  final bool working;
  final String? failure;

  /// Whether Fix changes its status (else its assignees).
  final bool byStatus;
  final bool enabled;
  final ValueChanged<bool> onChanged;

  /// Picks the status fix (true) or the assignee one.
  final ValueChanged<bool> onChoice;
  final VoidCallback onOpen;

  /// Fixes just this issue, the way it's set.
  final VoidCallback onFix;

  /// Why it's listed.
  String get _reason => switch (mismatch.kind) {
    MismatchKind.noQaInReview => 'No QA assigned to verify',
    MismatchKind.rdInReview => 'RD still assigned',
    MismatchKind.qaInTodo when mismatch.fix == null => 'Only QA assigned',
    MismatchKind.qaInTodo => 'QA assigned',
  };

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final muted = TextStyle(color: scheme.onSurfaceVariant, fontSize: 12);
    Widget statusPill(String? status, {Key? key}) => LabelPill(
      key: key,
      name: switch (status) {
        final status? when status.isNotEmpty => status,
        _ => 'No status',
      },
      hex: (status ?? '').statusHex,
      dark: dark,
      fontSize: 11,
      leading: GitHubStatusIcon(
        status: status,
        size: 12,
        color: LabelPill.foregroundFor((status ?? '').statusHex, dark: dark),
      ),
    );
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
    Widget assignees(List<String> logins) => Wrap(
      spacing: 6,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        for (final login in logins)
          person(
            login,
            issue.assigneeAvatars[login] ??
                (login == issue.author ? issue.authorAvatar : null),
          ),
      ],
    );
    // A fix's line: a radio dot when there's a choice, its kind's icon,
    // then now → after.
    Widget option({
      required Key key,
      required bool status,
      required bool choice,
      required Widget now,
      required Widget after,
    }) {
      final picked = status == byStatus;
      final line = Padding(
        padding: const EdgeInsets.symmetric(vertical: 3),
        child: Row(
          children: [
            if (choice) ...[
              Icon(
                picked ? Icons.radio_button_checked : Icons.radio_button_off,
                size: 14,
                color: picked ? scheme.primary : scheme.onSurfaceVariant,
              ),
              const SizedBox(width: 6),
            ],
            Icon(
              status ? Icons.adjust : Icons.person_outline,
              size: 14,
              color: scheme.onSurfaceVariant,
            ),
            const SizedBox(width: 6),
            Flexible(
              child: Wrap(
                spacing: 6,
                runSpacing: 2,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  now,
                  Icon(Icons.arrow_forward, size: 12, color: scheme.primary),
                  after,
                ],
              ),
            ),
          ],
        ),
      );
      return Opacity(
        key: key,
        opacity: picked || !choice ? 1 : 0.45,
        child: choice
            ? InkWell(
                borderRadius: BorderRadius.circular(4),
                onTap: enabled && !picked ? () => onChoice(status) : null,
                child: line,
              )
            : line,
      );
    }

    final fixable = mismatch.fixable;
    final fixes = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // One line per fix, each "now → after"; with both, the picked
        // one (assignees at first) is marked and the other dimmed.
        for (final (byStatus: viaStatus, :now, :after) in [
          if (mismatch.fix case final fix?)
            (
              byStatus: false,
              now: issue.assignees.isEmpty
                  ? Text('Unassigned', style: muted)
                  : assignees(issue.assignees),
              after: assignees(fix),
            ),
          if (mismatch.status case final status?)
            (
              byStatus: true,
              now: statusPill(
                issue.status,
                key: ValueKey('assignee-check-status-${issue.number}'),
              ),
              after: statusPill(status),
            ),
        ])
          option(
            key: ValueKey(
              'assignee-check-choice-${issue.number}-'
              '${viaStatus ? 'status' : 'assignees'}',
            ),
            status: viaStatus,
            choice: mismatch.fix != null && mismatch.status != null,
            now: now,
            after: after,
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
    );

    // Tapping checks / unchecks it, except the title and why (right of the
    // checkbox, above the line), which open it on GitHub. Below the line:
    // the fixes, then Fix (just this one) at the bottom right.
    return InkWell(
      key: ValueKey('assignee-check-issue-${issue.number}'),
      onTap: enabled && fixable ? () => onChanged(!checked) : null,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(6, 8, 12, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  key: ValueKey('assignee-check-box-${issue.number}'),
                  width: 30,
                  height: 22,
                  child: Transform.scale(
                    scale: 0.85,
                    // No fix: nothing to check (it only opens on GitHub).
                    child: Checkbox(
                      value: fixable && checked,
                      onChanged: enabled && fixable
                          ? (on) => onChanged(on ?? false)
                          : null,
                      materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      visualDensity: VisualDensity.compact,
                    ),
                  ),
                ),
                const SizedBox(width: 4),
                // Title and why: opens the issue on GitHub.
                Expanded(
                  child: InkWell(
                    key: ValueKey('assignee-check-open-${issue.number}'),
                    borderRadius: BorderRadius.circular(4),
                    onTap: onOpen,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(
                          '#${issue.number} ${issue.title}',
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.bodyMedium,
                        ),
                        const SizedBox(height: 2),
                        Text(
                          _reason,
                          key: ValueKey(
                            'assignee-check-reason-${issue.number}',
                          ),
                          style: muted,
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
            // Sets the fixes apart from the title and why.
            Padding(
              padding: const EdgeInsets.fromLTRB(34, 6, 0, 4),
              child: Divider(
                height: 1,
                color: scheme.outlineVariant.withValues(alpha: 0.5),
              ),
            ),
            Padding(
              padding: const EdgeInsets.only(left: 34),
              child: Row(
                children: [
                  Expanded(child: fixes),
                  const SizedBox(width: 12),
                  if (working)
                    const Padding(
                      padding: EdgeInsets.symmetric(horizontal: 22),
                      child: SizedBox.square(
                        dimension: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      ),
                    )
                  else if (fixable)
                    Tooltip(
                      message: 'Fix just this issue on GitHub',
                      // Same look as Fix (N) below, a size smaller.
                      child: FilledButton(
                        key: ValueKey('assignee-check-fix-${issue.number}'),
                        onPressed: enabled ? onFix : null,
                        style: FilledButton.styleFrom(
                          visualDensity: VisualDensity.compact,
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                          minimumSize: const Size(0, 30),
                          padding: const EdgeInsets.symmetric(horizontal: 12),
                          textStyle: const TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        child: const Text('Fix'),
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
