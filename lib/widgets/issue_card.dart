import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../github_issues.dart';
import '../issue_monitor.dart';
import '../view_settings.dart';
import 'label_filter_page.dart';
import 'label_pill.dart';
import 'status_style.dart';
import 'wheel_scroll_row.dart';

const _bannerHeight = 38.0;

/// Bottom strip with the severity / status tags; Sirius' card footer height.
const _footerHeight = 30.0;

/// Strip under the header showing the watch's tags.
const _tagRowHeight = 26.0;

/// A card's header total: [repo]'s issues (already narrowed by
/// [labelFilter]) after the Status setting and the toolbar's role
/// ([assignees], lowercase logins; null = everyone), null while loading,
/// and the GitHub search listing the same issues. The menu bar's Projects
/// show it too.
({int? count, Uri url}) cardTotal(
  WatchedIssues repo, {
  required Set<String> hiddenStatuses,
  Set<String>? labelFilter,
  Set<String>? assignees,
}) {
  final issues = [
    for (final issue in repo.snapshot?.issues ?? const <GitHubIssue>[])
      if (assignees == null ||
          issue.assignees.any(
            (login) => assignees.contains(login.toLowerCase()),
          ))
        issue,
  ];
  final hidden = hiddenStatuses.intersection({
    for (final issue in issues) issue.status ?? '',
  });
  // GitHub can't search by team: the role's people on these issues.
  final people = assignees == null
      ? null
      : {
          for (final issue in issues)
            for (final login in issue.assignees)
              if (assignees.contains(login.toLowerCase())) login,
        };
  return (
    count: repo.snapshot == null
        ? null
        : issues.where((issue) => !hidden.contains(issue.status ?? '')).length,
    url: withLabelQuery(
      withAssigneesQuery(repo.watch.urlWithoutStatuses(hidden), people),
      labelFilter,
    ),
  );
}

class IssueCard extends StatelessWidget {
  const IssueCard({
    super.key,
    required this.repo,
    required this.watches,
    required this.hiddenStatuses,
    required this.collapsed,
    required this.onOpenGitHub,
    required this.onCollapse,
    required this.onOpenGroup,
    this.allIssues = const [],
    this.labelFilter,
    this.onLabelFilter,
    this.onAddWatch,
    this.onRemoveWatch,
    this.cardedTags = const {},
    this.reorderIndex,
    this.cardHeight = ViewSettings.defaultCardHeight,
    this.showCounts = false,
    this.groupByLabel = false,
    this.onCheckAssignees,
    this.onOpenNewIssues,
    this.qaMembers,
    this.rdMembers,
    this.assignees,
  });

  /// The toolbar's role: only issues assigned to one of these logins
  /// (lowercase) count on the chart, total and footer; null = everyone.
  final Set<String>? assignees;

  /// Opens the card's Assignee check: issues whose status doesn't match
  /// their assignees' team; the tag row's right end shows how many there
  /// are.
  final VoidCallback? onCheckAssignees;

  /// The red unassigned badge was tapped (they open on GitHub too).
  final VoidCallback? onOpenNewIssues;

  /// QA team logins (lowercase); null until loaded.
  final Set<String>? qaMembers;

  /// RD team logins (lowercase); null until loaded. In review issues with
  /// RD still assigned alongside others count for Assignee check too.
  final Set<String>? rdMembers;

  /// Whole card height (Settings → Card height); the chart gets what the
  /// header, tag row and footer leave.
  final double cardHeight;

  /// Settings → Count: numbers inside each bar segment.
  final bool showCounts;

  /// The toolbar's bar toggle: one bar per feature label (an issue with
  /// several counts in each; Basic labels left out) instead of one per
  /// assignee.
  final bool groupByLabel;

  /// Already narrowed by [labelFilter]; [allIssues] is the unfiltered list
  /// the label menu is built from.
  final WatchedIssues repo;
  final List<GitHubIssue> allIssues;
  final Set<String>? labelFilter;
  final ValueChanged<Set<String>?>? onLabelFilter;
  final AddTagWatch? onAddWatch;
  final RemoveTagWatch? onRemoveWatch;

  /// Tags on this repo that already have a single-tag card of their own.
  final Set<String> cardedTags;

  final List<IssueWatch> watches;
  final Set<String> hiddenStatuses;
  final bool collapsed;
  final ValueChanged<Uri> onOpenGitHub;
  final VoidCallback onCollapse;
  final void Function(IssueWatch watch, Set<String> hiddenStatuses) onOpenGroup;

  /// Index in the enclosing [ReorderableList]; shows a drag handle when set.
  final int? reorderIndex;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final repository = repo.watch.repository;
    // Narrowed to the toolbar's role, if one is picked.
    final roleSnapshot = switch ((repo.snapshot, assignees)) {
      (final snapshot?, final who?) => IssueSnapshot([
        for (final issue in snapshot.issues)
          if (issue.assignees.any((login) => who.contains(login.toLowerCase())))
            issue,
      ]),
      (final snapshot, _) => snapshot,
    };
    final counts = <String, int>{};
    for (final issue in roleSnapshot?.issues ?? const <GitHubIssue>[]) {
      counts.update(
        issue.status ?? '',
        (count) => count + 1,
        ifAbsent: () => 1,
      );
    }
    final hiddenInRepo = hiddenStatuses.intersection(counts.keys.toSet());
    final allHidden = counts.isNotEmpty && hiddenInRepo.length == counts.length;
    final visibleIssues =
        roleSnapshot?.withoutStatuses(hiddenInRepo).issues ??
        const <GitHubIssue>[];
    // Unassigned issues wait for someone to pick them up, so they count
    // whatever the Status setting hides or the toolbar's role.
    // Issues whose status doesn't match their assignees' team (Assignee
    // check button); each case waits for its team to load.
    final mismatchCount = (repo.snapshot?.issues ?? const <GitHubIssue>[])
        .where(
          (issue) =>
              issue.assigneeMismatch(qa: qaMembers, rd: rdMembers) != null,
        )
        .length;
    final newCount = (repo.snapshot?.issues ?? const <GitHubIssue>[])
        .where((issue) => issue.assignees.isEmpty)
        .length;
    final severityCounts = <String, int>{};
    for (final issue in visibleIssues) {
      severityCounts.update(
        issue.severity,
        (count) => count + 1,
        ifAbsent: () => 1,
      );
    }
    // Every GitHub link from this card keeps the card's tags, so GitHub
    // shows the same issues the card counts.
    void openGitHub(Uri url) => onOpenGitHub(withLabelQuery(url, labelFilter));
    // The toolbar's role in GitHub's terms: its people on this card's issues
    // (GitHub can't search by team), so the total and the footer tags open
    // the same issues they count.
    final rolePeople = assignees == null
        ? null
        : {
            for (final issue in roleSnapshot?.issues ?? const <GitHubIssue>[])
              for (final login in issue.assignees)
                if (assignees!.contains(login.toLowerCase())) login,
          };
    void openRoleGitHub(Uri url) =>
        openGitHub(withAssigneesQuery(url, rolePeople));
    Uri severityUrl(String severity) {
      final url = IssueWatch(repository).urlWithoutStatuses(hiddenInRepo);
      return url.replace(
        queryParameters: {
          'q': '${url.queryParameters['q']} ${severity.severityQuery}',
        },
      );
    }

    final total = cardTotal(
      repo,
      hiddenStatuses: hiddenStatuses,
      labelFilter: labelFilter,
      assignees: assignees,
    );
    final dark = theme.brightness == Brightness.dark;
    final chartHeight =
        cardHeight - _bannerHeight - _footerHeight - _tagRowHeight;
    final cardBackground = dark ? const Color(0xff212121) : Colors.white;
    final headerBackground = dark ? Colors.black54 : const Color(0xffdce7f3);
    final footerBackground = dark ? Colors.black54 : const Color(0xffedf2f8);
    // Each bar: its group, its name under it, and its label (label bars
    // only).
    final visible =
        (allHidden
              ? <({WatchedIssues group, String name, String? label})>[]
              : groupByLabel
              ? _labelGroups(roleSnapshot, hiddenInRepo)
              : [
                  for (final group in _chartGroups(roleSnapshot, hiddenInRepo))
                    (group: group, name: group.watch.name, label: null),
                ])
          ..sort((a, b) {
            final byCount = (b.group.count ?? -1).compareTo(
              a.group.count ?? -1,
            );
            return byCount == 0
                ? a.name.toLowerCase().compareTo(b.name.toLowerCase())
                : byCount;
          });
    final maxCount = visible.fold(
      5,
      (int max, bar) => math.max(max, bar.group.count ?? 0),
    );

    return Material(
      color: cardBackground,
      clipBehavior: Clip.antiAlias,
      elevation: 2,
      shadowColor: dark ? Colors.black54 : const Color(0x2410233d),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(8),
        side: BorderSide(
          color: dark ? const Color(0xff161616) : const Color(0xffaac3de),
        ),
      ),
      child: Ink(
        decoration: BoxDecoration(
          // Dark wood planks behind the chart (dark mode only: the photo is
          // too dark for light mode's text).
          image: dark && !collapsed
              ? const DecorationImage(
                  image: AssetImage('assets/images/card_background.jpg'),
                  fit: BoxFit.cover,
                )
              : null,
        ),
        child: Column(
          children: [
            Ink(
              color: headerBackground,
              child: SizedBox(
                height: _bannerHeight,
                child: Row(
                  children: [
                    if (reorderIndex case final index?)
                      ReorderableDragStartListener(
                        index: index,
                        child: const MouseRegion(
                          cursor: SystemMouseCursors.grab,
                          child: KeyedSubtree(
                            key: ValueKey('card-drag'),
                            child: Padding(
                              padding: EdgeInsets.fromLTRB(12, 0, 6, 0),
                              child: SizedBox(
                                height: _bannerHeight,
                                child: Icon(
                                  Icons.drag_handle_outlined,
                                  size: 20,
                                ),
                              ),
                            ),
                          ),
                        ),
                      )
                    else
                      const SizedBox(width: 12),
                    // Name opens this repo's issue list in-app; the count
                    // opens the same issues on GitHub.
                    Expanded(
                      child: InkWell(
                        onTap: () => onOpenGroup(repo.watch, hiddenInRepo),
                        child: Align(
                          alignment: Alignment.centerLeft,
                          child: KeyedSubtree(
                            key: const ValueKey('card-title'),
                            child: Text(
                              repo.watch.repoName,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                    // Unassigned count just left of the total, outside the
                    // total's GitHub link so a near miss can't open GitHub.
                    if (newCount > 0)
                      _NewIssuesBadge(
                        count: newCount,
                        // On GitHub like the total: no:assignee, every
                        // status (like the count), with the card's tags.
                        onTap: () {
                          onOpenNewIssues?.call();
                          openGitHub(IssueWatch(repository, '').url);
                        },
                      ),
                    KeyedSubtree(
                      key: const ValueKey('card-count'),
                      child: InkWell(
                        onTap: () => onOpenGitHub(total.url),
                        child: Padding(
                          padding: EdgeInsets.fromLTRB(
                            newCount > 0 ? 4 : 8,
                            0,
                            18,
                            0,
                          ),
                          child: SizedBox(
                            height: _bannerHeight,
                            child: Center(
                              child: Text(
                                key: const ValueKey('card-total'),
                                // After the top bar's status filter, like the
                                // chart (and the GitHub link it opens).
                                '${total.count ?? '—'}',
                                style: const TextStyle(
                                  fontSize: 14,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            // Tag row: tapping anywhere on it (icon or tags) opens the
            // card's tag list.
            Ink(
              // The top bar's color at half its opacity.
              color: headerBackground.withValues(
                alpha: headerBackground.a * 0.5,
              ),
              child: InkWell(
                key: const ValueKey('tag-filter'),
                onTap: switch (onLabelFilter) {
                  null => null,
                  final onChanged => () => openTagList(
                    context,
                    repository: repository,
                    issues: [
                      for (final issue in allIssues)
                        if (!hiddenStatuses.contains(issue.status ?? '')) issue,
                    ],
                    // Counts follow the toolbar's role; tags with none of
                    // its issues stay listed at 0.
                    countIn: switch (assignees) {
                      null => null,
                      final who => [
                        for (final issue in allIssues)
                          if (!hiddenStatuses.contains(issue.status ?? '') &&
                              issue.assignees.any(
                                (login) => who.contains(login.toLowerCase()),
                              ))
                            issue,
                      ],
                    },
                    selected: labelFilter,
                    onChanged: onChanged,
                    onAddWatch: onAddWatch,
                    onRemoveWatch: onRemoveWatch,
                    carded: cardedTags,
                    // Just that tag, with the statuses and role its count
                    // uses (not the card's own tag filter).
                    onOpenTag: (label) => onOpenGitHub(
                      withAssigneesQuery(
                        withLabelQuery(
                          IssueWatch(
                            repository,
                          ).urlWithoutStatuses(hiddenInRepo),
                          {label},
                        ),
                        rolePeople,
                      ),
                    ),
                  ),
                },
                child: SizedBox(
                  height: _tagRowHeight,
                  child: Row(
                    children: [
                      const Padding(
                        padding: EdgeInsets.fromLTRB(12, 0, 6, 0),
                        child: Icon(Icons.sell_outlined, size: 13),
                      ),
                      Expanded(
                        child: _TagPills(
                          labels: labelFilter,
                          issues: allIssues,
                          dark: dark,
                        ),
                      ),
                      // Only when some status and assignee don't match.
                      if ((onCheckAssignees, mismatchCount) case (
                        final onCheck?,
                        > 0,
                      ))
                        _AssigneeCheckButton(
                          count: mismatchCount,
                          onTap: onCheck,
                        )
                      else
                        const SizedBox(width: 12),
                    ],
                  ),
                ),
              ),
            ),
            // Collapse / expand and height changes slide, like Sirius' card
            // AnimatedContainer. The chart keeps its full height inside and
            // is clipped, so bars don't squash mid-animation.
            AnimatedContainer(
              key: const ValueKey('card-chart'),
              duration: const Duration(milliseconds: 200),
              curve: Curves.easeInOut,
              height: collapsed ? 0 : chartHeight,
              clipBehavior: Clip.hardEdge,
              decoration: BoxDecoration(
                color: dark ? null : const Color(0xfff1f4f8),
              ),
              child: OverflowBox(
                alignment: Alignment.topCenter,
                minHeight: chartHeight,
                maxHeight: chartHeight,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(8, 8, 8, 6),
                  child: visible.isEmpty
                      ? Center(
                          child: Text(
                            repo.snapshot == null
                                ? (repo.error == null
                                      ? 'Loading open issues…'
                                      : 'Unable to load open issues')
                                : allHidden
                                ? 'All statuses hidden'
                                : 'No matching open issues',
                          ),
                        )
                      : Row(
                          children: [
                            for (final (:group, :name, :label) in visible)
                              Expanded(
                                child: _MemberBar(
                                  key: label == null
                                      ? ValueKey(group.watch)
                                      : ValueKey('label-bar-$label'),
                                  group: group,
                                  name: name,
                                  shortenName: label == null,
                                  maxCount: maxCount,
                                  statusOrder: counts.keys,
                                  showCounts: showCounts,
                                  onTap: () {
                                    // A label: its issues on GitHub, with
                                    // the statuses and role it counts.
                                    if (label != null) {
                                      openRoleGitHub(
                                        withLabelQuery(
                                          IssueWatch(
                                            repository,
                                          ).urlWithoutStatuses(hiddenInRepo),
                                          {label},
                                        ),
                                      );
                                      return;
                                    }
                                    final watch = group.watch;
                                    if (watch.assignee?.isNotEmpty == true) {
                                      openGitHub(
                                        watch.urlWithoutStatuses(hiddenInRepo),
                                      );
                                    } else {
                                      onOpenGroup(watch, hiddenInRepo);
                                    }
                                  },
                                ),
                              ),
                          ],
                        ),
                ),
              ),
            ),
            Ink(
              color: footerBackground,
              child: SizedBox(
                height: _footerHeight,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  child: Row(
                    children: [
                      Expanded(
                        child: // Ink tags paint on the nearest Material; give them one that clips.
                        Material(
                          type: MaterialType.transparency,
                          clipBehavior: Clip.hardEdge,
                          child: WheelScrollRow(
                            key: const ValueKey('footer-tags'),
                            child: Row(
                              children: [
                                for (final severity in severities)
                                  if (severityCounts[severity]
                                      case final count?)
                                    _Tag(
                                      label: '$severity: $count',
                                      color: severity.severityTagColor(context),
                                      tooltip:
                                          'Open $severity issues on GitHub',
                                      onTap: () =>
                                          openRoleGitHub(severityUrl(severity)),
                                    ),
                                for (final entry in counts.entries)
                                  _Tag(
                                    label:
                                        '${entry.key.statusLabel}: ${entry.value}',
                                    color: entry.key.colorFor(context),
                                    tooltip:
                                        'Open ${entry.key.statusLabel} on GitHub',
                                    onTap: () => openRoleGitHub(
                                      IssueWatch(
                                        repository,
                                        null,
                                        entry.key,
                                      ).url,
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        ),
                      ),
                      IconButton(
                        onPressed: onCollapse,
                        constraints: const BoxConstraints.tightFor(
                          width: 20,
                          height: _footerHeight,
                        ),
                        padding: EdgeInsets.zero,
                        icon: Icon(
                          collapsed
                              ? Icons.keyboard_arrow_down
                              : Icons.keyboard_arrow_up,
                          size: 20,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// One bar per feature label on [issues] (already narrowed to the
  /// toolbar's role) after the [hidden] statuses; an issue with several
  /// counts in each. Basic labels (bug, S1, ios…) and No labels get none.
  List<({WatchedIssues group, String name, String? label})> _labelGroups(
    IssueSnapshot? issues,
    Set<String> hidden,
  ) {
    final byLabel = <String, List<GitHubIssue>>{};
    for (final issue
        in issues?.withoutStatuses(hidden).issues ?? const <GitHubIssue>[]) {
      for (final label in issue.labels) {
        if (isBasicTag(label)) continue;
        (byLabel[label] ??= []).add(issue);
      }
    }
    return [
      for (final MapEntry(key: label, value: list) in byLabel.entries)
        (
          group: WatchedIssues(
            repo.watch,
            snapshot: IssueSnapshot(list),
            failure: repo.failure,
          ),
          name: label,
          label: label,
        ),
    ];
  }

  List<WatchedIssues> _chartGroups(IssueSnapshot? issues, Set<String> hidden) {
    final snapshot = issues?.withoutStatuses(hidden);
    if (watches.every((watch) => watch.hasFilters)) {
      return [
        for (final watch in watches)
          if (watch.assignee != '' && !hidden.contains(watch.status))
            WatchedIssues(
              watch,
              snapshot: snapshot?.forWatch(watch),
              failure: repo.failure,
            ),
      ];
    }

    final members = <String, List<GitHubIssue>>{};
    for (final issue in snapshot?.issues ?? const <GitHubIssue>[]) {
      for (final assignee in issue.assignees) {
        // With a role picked, bars only for that role's people.
        if (assignees case final who?
            when !who.contains(assignee.toLowerCase())) {
          continue;
        }
        (members[assignee] ??= []).add(issue);
      }
    }
    return [
      for (final member in members.entries)
        WatchedIssues(
          IssueWatch(repo.watch.repository, member.key),
          snapshot: IssueSnapshot(member.value),
          failure: repo.failure,
        ),
    ];
  }
}

class _MemberBar extends StatefulWidget {
  const _MemberBar({
    super.key,
    required this.group,
    required this.name,
    this.shortenName = true,
    required this.maxCount,
    required this.statusOrder,
    required this.onTap,
    this.showCounts = false,
  });

  final WatchedIssues group;

  /// Under the bar: an assignee's short login or a label.
  final String name;

  /// A login may drop its surname when it doesn't fit; a label shrinks.
  final bool shortenName;
  final int maxCount;
  final Iterable<String> statusOrder;
  final VoidCallback onTap;
  final bool showCounts;

  @override
  State<_MemberBar> createState() => _MemberBarState();
}

class _MemberBarState extends State<_MemberBar> {
  /// A login's given name, without the surname and any initials before it:
  /// WinnieYCWu → Winnie, MikeYLChen → Mike, PinXuanLiu → PinXuan.
  static final _nameWithSurname = RegExp(r'^(.*[a-z])[A-Z]*[A-Z][a-z]+$');
  bool _hovered = false;
  bool _pressed = false;

  String _nameThatFits(
    BuildContext context,
    double width,
    TextStyle style,
    String countLabel,
  ) {
    final name = widget.name;
    if (!widget.shortenName) return name;
    final givenName = _nameWithSurname.firstMatch(name)?.group(1);
    if (givenName == null) return name;

    final painter = TextPainter(
      text: TextSpan(
        text: '$name  $countLabel',
        style: DefaultTextStyle.of(context).style.merge(style),
      ),
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
      locale: Localizations.maybeLocaleOf(context),
    )..layout();
    final fits = painter.width <= width;
    painter.dispose();
    return fits ? name : givenName;
  }

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final group = widget.group;
    final count = group.count;
    final counts = <String, int>{};
    final severityCounts = <String, int>{};
    for (final issue in group.snapshot?.issues ?? const <GitHubIssue>[]) {
      counts.update(
        issue.status ?? '',
        (count) => count + 1,
        ifAbsent: () => 1,
      );
      severityCounts.update(
        issue.severity,
        (count) => count + 1,
        ifAbsent: () => 1,
      );
    }
    final segments = [
      for (final severity in severities)
        if (severityCounts[severity] case final count?)
          (severity: severity, count: count),
    ];
    final tooltip = [
      if (segments.isNotEmpty) ...[
        segments
            .map((segment) => '${segment.severity}: ${segment.count}')
            .join(' · '),
        [
          for (final status in widget.statusOrder)
            if (counts[status] case final count?)
              '${status.statusLabel}: $count',
        ].join(' · '),
      ],
      if (group.error != null)
        count == null ? 'Failed to load' : 'Last results'
      else if (count == null)
        'Loading'
      else if (segments.isEmpty)
        'No matching issues',
    ].join('\n');
    const labelStyle = TextStyle(fontWeight: FontWeight.w700, fontSize: 11);

    // Described for screen readers only; no hover popup.
    return Semantics(
      tooltip: tooltip,
      child: InkWell(
        onTap: widget.onTap,
        onHover: (hovered) => setState(() => _hovered = hovered),
        // No ripple over the whole column: pressing lightens the bar itself,
        // the same area hovering lights up.
        onHighlightChanged: (pressed) => setState(() => _pressed = pressed),
        hoverColor: Colors.transparent,
        highlightColor: Colors.transparent,
        splashFactory: NoSplash.splashFactory,
        borderRadius: BorderRadius.circular(7),
        child: Column(
          children: [
            Expanded(
              child: LayoutBuilder(
                builder: (context, constraints) => Stack(
                  alignment: Alignment.bottomCenter,
                  children: [
                    if (count != null && count > 0)
                      // No animation: bars must follow window resizes 1:1.
                      SizedBox(
                        width: constraints.maxWidth * 0.8,
                        height: math.max(
                          3,
                          (constraints.maxHeight - 2) * count / widget.maxCount,
                        ),
                        child: ClipRRect(
                          borderRadius: const BorderRadius.vertical(
                            top: Radius.circular(4),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              for (final segment in segments.reversed)
                                Expanded(
                                  flex: segment.count,
                                  child: ColoredBox(
                                    color:
                                        Color.lerp(
                                          segment.severity.severityColor(
                                            context,
                                          ),
                                          dark ? Colors.white : Colors.black,
                                          _pressed
                                              ? 0.32
                                              : _hovered
                                              ? 0.18
                                              : 0,
                                        )!.withValues(
                                          alpha: group.error == null ? 1 : 0.60,
                                        ),
                                    child: widget.showCounts
                                        ? _SegmentCount(segment.count)
                                        : null,
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ),
                    // Sirius' chart guide: gray, rounded ends.
                    Container(
                      width: constraints.maxWidth * 0.9,
                      height: 1.5,
                      decoration: BoxDecoration(
                        color: dark
                            ? Colors.grey.shade700
                            : const Color(0x8A5F6E82),
                        borderRadius: BorderRadius.circular(4),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 4),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 2),
              // Like Sirius: shrink the label to fit instead of truncating it.
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final countLabel = count?.toString() ?? '—';
                  // A label wraps onto a second line instead of
                  // shrinking; the same two-line height under every bar
                  // keeps them aligned.
                  if (!widget.shortenName) {
                    return SizedBox(
                      height: 27,
                      child: Center(
                        child: Text.rich(
                          TextSpan(
                            children: [
                              TextSpan(text: '${widget.name} $countLabel'),
                              if (group.error != null)
                                const WidgetSpan(
                                  alignment: PlaceholderAlignment.middle,
                                  child: Padding(
                                    padding: EdgeInsets.only(left: 2),
                                    child: Icon(
                                      Icons.warning_amber_rounded,
                                      size: 12,
                                    ),
                                  ),
                                ),
                            ],
                          ),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          textAlign: TextAlign.center,
                          style: labelStyle.copyWith(height: 1.15),
                        ),
                      ),
                    );
                  }
                  // Fixed height keeps every bar's baseline aligned.
                  return SizedBox(
                    height: 16,
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            _nameThatFits(
                              context,
                              constraints.maxWidth,
                              labelStyle,
                              countLabel,
                            ),
                            maxLines: 1,
                            style: labelStyle,
                          ),
                          const SizedBox(width: 3),
                          Text(countLabel, style: labelStyle),
                          if (group.error != null)
                            const Padding(
                              padding: EdgeInsets.only(left: 2),
                              child: Icon(
                                Icons.warning_amber_rounded,
                                size: 12,
                              ),
                            ),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Unassigned ("new") issues: a red count bubble left of the header's
/// issue count, like an app badge. Tapping opens them on GitHub.
class _NewIssuesBadge extends StatelessWidget {
  const _NewIssuesBadge({required this.count, required this.onTap});

  final int count;

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: 'Open unassigned issues on GitHub',
      child: GestureDetector(
        key: const ValueKey('new-issues'),
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: MouseRegion(
          cursor: SystemMouseCursors.click,
          // The whole header height and some side room are the target, not
          // just the small bubble.
          child: SizedBox(
            height: _bannerHeight,
            child: Padding(
              padding: const EdgeInsets.only(left: 8, right: 2),
              child: Center(
                child: Container(
                  constraints: const BoxConstraints(minWidth: 16),
                  height: 16,
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: const Color(0xffe5383b),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    '$count',
                    semanticsLabel: '$count unassigned',
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 9.5,
                      fontWeight: FontWeight.w700,
                      height: 1,
                      fontFeatures: [FontFeature.tabularFigures()],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The tag row's right end: how many issues' status doesn't match their
/// assignees' team (shown only when some don't); opens Assignee check. Its
/// own tap, not the tag list's.
class _AssigneeCheckButton extends StatelessWidget {
  const _AssigneeCheckButton({required this.count, required this.onTap});

  final int count;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final color = Theme.of(context).colorScheme.onSurface;
    return Tooltip(
      message:
          "Assignee check: ${plural(count, 'issue')} whose status doesn't "
          "match the assignee's team",
      child: InkWell(
        key: const ValueKey('assignee-check'),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(8, 0, 12, 0),
          child: SizedBox(
            height: _tagRowHeight,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.warning_amber_outlined, size: 14, color: color),
                const SizedBox(width: 3),
                Text(
                  '$count',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: color,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Tag extends StatelessWidget {
  const _Tag({
    required this.label,
    required this.color,
    required this.tooltip,
    required this.onTap,
  });

  final String label;
  final Color color;
  final String tooltip;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    const radius = BorderRadius.all(Radius.circular(4));

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 2),
      // Described for screen readers only; no hover popup.
      child: Semantics(
        tooltip: tooltip,
        child: Semantics(
          button: true,
          child: InkWell(
            borderRadius: radius,
            onTap: onTap,
            child: Ink(
              // Smaller than Sirius' 18 so it sits like Sirius' tags in a
              // card of Polaris' proportions.
              height: 15,
              padding: const EdgeInsets.symmetric(horizontal: 4),
              decoration: BoxDecoration(color: color, borderRadius: radius),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    label,
                    maxLines: 1,
                    style: TextStyle(
                      // Dark text on light fills (the light-mode S1 pink).
                      color: color.computeLuminance() > 0.4
                          ? Colors.black87
                          : Colors.white,
                      fontWeight: FontWeight.w400,
                      fontSize: 9,
                      height: 1,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// One line of the card's saved tags as pills, or "All labels" when it has
/// none. Overflowing pills scroll sideways (mouse wheel or drag).
class _TagPills extends StatelessWidget {
  const _TagPills({
    required this.labels,
    required this.issues,
    required this.dark,
  });

  final Set<String>? labels;
  final List<GitHubIssue> issues;
  final bool dark;

  @override
  Widget build(BuildContext context) {
    final colors = <String, String>{
      for (final issue in issues) ...issue.labelColors,
    };
    final labels = this.labels;
    final names = switch (labels) {
      null => const [''],
      final labels when labels.isEmpty => const <String>[],
      final labels =>
        labels.toList()..sort(
          // "No labels" ('') last, the rest alphabetically.
          (a, b) => a.isEmpty != b.isEmpty
              ? (a.isEmpty ? 1 : -1)
              : a.toLowerCase().compareTo(b.toLowerCase()),
        ),
    };
    Widget pill(String text, String? hex, Key key) => Padding(
      key: key,
      padding: const EdgeInsets.only(right: 4),
      child: LabelPill(name: text, hex: hex, dark: dark, fontSize: 10),
    );
    return WheelScrollRow(
      key: const ValueKey('tag-pills'),
      child: Row(
        children: [
          if (labels == null)
            pill('All labels', null, const ValueKey('tag-pill-all'))
          else if (names.isEmpty)
            pill('No labels selected', null, const ValueKey('tag-pill-none'))
          else
            for (final name in names)
              pill(
                name.isEmpty ? 'No labels' : name,
                name.isEmpty ? null : colors[name],
                ValueKey('tag-pill-$name'),
              ),
        ],
      ),
    );
  }
}

/// A bar segment's issue count, like Sirius' Count option; left out when
/// the segment is too short to fit it.
class _SegmentCount extends StatelessWidget {
  const _SegmentCount(this.count);

  final int count;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) => constraints.maxHeight < 11
        ? const SizedBox.shrink()
        : Center(
            child: Text(
              '$count',
              maxLines: 1,
              overflow: TextOverflow.clip,
              style: const TextStyle(
                color: Colors.white70,
                fontSize: 10,
                height: 1,
              ),
            ),
          ),
  );
}
