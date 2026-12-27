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

/// Strip under the header showing the watch's tags.
const _tagRowHeight = 26.0;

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
    this.cardedTags = const {},
    this.tagPills,
    this.tagFilter,
    this.onTagTap,
    this.onAllTagsTap,
    this.onTagReset,
    this.reorderIndex,
    this.cardHeight = ViewSettings.defaultCardHeight,
    this.showCounts = false,
    this.animateHeight = true,
  });

  /// Off for Full Page cards, whose height follows the window as it resizes.
  final bool animateHeight;

  /// Whole card height (Settings → Card height); the chart gets what the
  /// header, tag row and footer leave.
  final double cardHeight;

  /// Settings → Count: numbers inside each bar segment.
  final bool showCounts;

  /// Already narrowed by [labelFilter]; [allIssues] is the unfiltered list
  /// the label menu is built from.
  final WatchedIssues repo;
  final List<GitHubIssue> allIssues;
  final Set<String>? labelFilter;
  final ValueChanged<Set<String>?>? onLabelFilter;
  final AddTagWatch? onAddWatch;

  /// Tags on this repo that already have a single-tag card of their own.
  final Set<String> cardedTags;

  /// Pills on the tag row; `null` shows the collapsed "All tags" pill.
  final List<TagRowPill>? tagPills;

  /// Tags in effect right now (saved tags minus temporary toggles); GitHub
  /// links from this card use it. `null` = every issue.
  final Set<String>? tagFilter;

  /// Temporarily turns one tag on or off (not saved).
  final ValueChanged<String>? onTagTap;

  /// Expands "All tags" into one pill per tag.
  final VoidCallback? onAllTagsTap;

  /// Shown as the row's x while temporary changes are active.
  final VoidCallback? onTagReset;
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
    final counts = <String, int>{};
    for (final issue in repo.snapshot?.issues ?? const <GitHubIssue>[]) {
      counts.update(
        issue.status ?? '',
        (count) => count + 1,
        ifAbsent: () => 1,
      );
    }
    final hiddenInRepo = hiddenStatuses.intersection(counts.keys.toSet());
    final allHidden = counts.isNotEmpty && hiddenInRepo.length == counts.length;
    final visibleIssues =
        repo.snapshot?.withoutStatuses(hiddenInRepo).issues ??
        const <GitHubIssue>[];
    final newCount = visibleIssues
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
    void openGitHub(Uri url) => onOpenGitHub(withLabelQuery(url, tagFilter));
    Uri severityUrl(String severity) {
      final url = IssueWatch(repository).urlWithoutStatuses(hiddenInRepo);
      return url.replace(
        queryParameters: {
          'q': '${url.queryParameters['q']} ${severity.severityQuery}',
        },
      );
    }

    final dark = theme.brightness == Brightness.dark;
    final chartHeight = cardHeight - 2 * _bannerHeight - _tagRowHeight;
    final cardBackground = dark ? const Color(0xff212121) : Colors.white;
    final headerBackground = dark ? Colors.black54 : const Color(0xffdce7f3);
    final footerBackground = dark ? Colors.black54 : const Color(0xffedf2f8);
    final visible = (allHidden ? <WatchedIssues>[] : _chartGroups(hiddenInRepo))
      ..sort((a, b) {
        final byCount = (b.count ?? -1).compareTo(a.count ?? -1);
        return byCount == 0 ? a.watch.name.compareTo(b.watch.name) : byCount;
      });
    final maxCount = visible.fold(
      5,
      (int max, group) => math.max(max, group.count ?? 0),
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
          image: dark && !collapsed
              ? const DecorationImage(
                  image: AssetImage('assets/chart-background.jpg'),
                  fit: BoxFit.cover,
                  colorFilter: ColorFilter.mode(
                    Color(0x40000000),
                    BlendMode.darken,
                  ),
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
                    KeyedSubtree(
                      key: const ValueKey('card-count'),
                      child: InkWell(
                        onTap: () => openGitHub(
                          repo.watch.urlWithoutStatuses(hiddenInRepo),
                        ),
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(8, 0, 18, 0),
                          child: SizedBox(
                            height: _bannerHeight,
                            child: Center(
                              child: Text(
                                repo.count?.toString() ?? '—',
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
            // Tag row: filter icon opens the saved tag list; tapping a pill
            // toggles it for now only, and the x undoes those toggles.
            Ink(
              // The top bar's color at half its opacity.
              color: headerBackground.withValues(
                alpha: headerBackground.a * 0.5,
              ),
              child: SizedBox(
                height: _tagRowHeight,
                child: Row(
                  children: [
                    InkResponse(
                      key: const ValueKey('tag-filter'),
                      radius: 14,
                      onTap: switch (onLabelFilter) {
                        null => null,
                        final onChanged => () => openTagList(
                          context,
                          repository: repository,
                          issues: [
                            for (final issue in allIssues)
                              if (!hiddenStatuses.contains(issue.status ?? ''))
                                issue,
                          ],
                          selected: labelFilter,
                          onChanged: onChanged,
                          onAddWatch: onAddWatch,
                          carded: cardedTags,
                        ),
                      },
                      child: const Padding(
                        padding: EdgeInsets.fromLTRB(12, 0, 6, 0),
                        child: Icon(Icons.sell_outlined, size: 13),
                      ),
                    ),
                    Expanded(
                      child: _TagPills(
                        pills: tagPills,
                        issues: allIssues,
                        dark: dark,
                        onTap: onTagTap,
                        onAllTap: onAllTagsTap,
                      ),
                    ),
                    if (onTagReset case final reset?)
                      InkResponse(
                        key: const ValueKey('tag-reset'),
                        radius: 14,
                        onTap: reset,
                        child: const Padding(
                          padding: EdgeInsets.fromLTRB(6, 0, 12, 0),
                          child: Icon(Icons.close, size: 13),
                        ),
                      )
                    else
                      const SizedBox(width: 12),
                  ],
                ),
              ),
            ),
            // Collapse / expand and height changes slide, like Sirius' card
            // AnimatedContainer. The chart keeps its full height inside and
            // is clipped, so bars don't squash mid-animation.
            AnimatedContainer(
              key: const ValueKey('card-chart'),
              duration: animateHeight
                  ? const Duration(milliseconds: 200)
                  : Duration.zero,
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
                            for (final group in visible)
                              Expanded(
                                child: _MemberBar(
                                  key: ValueKey(group.watch),
                                  group: group,
                                  maxCount: maxCount,
                                  statusOrder: counts.keys,
                                  showCounts: showCounts,
                                  onTap: () {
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
                height: _bannerHeight,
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
                                if (newCount > 0)
                                  _Tag(
                                    label: 'New: $newCount',
                                    color: dark
                                        ? Colors.pink.shade900
                                        : const Color(0xffa22a6d),
                                    tooltip: 'View unassigned issues',
                                    onTap: () => onOpenGroup(
                                      IssueWatch(repository, ''),
                                      hiddenInRepo,
                                    ),
                                  ),
                                for (final severity in severities)
                                  if (severityCounts[severity]
                                      case final count?)
                                    _Tag(
                                      label: '$severity: $count',
                                      color: severity.severityTagColor(context),
                                      tooltip:
                                          'Open $severity issues on GitHub',
                                      onTap: () =>
                                          openGitHub(severityUrl(severity)),
                                    ),
                                for (final entry in counts.entries)
                                  _Tag(
                                    label:
                                        '${entry.key.statusLabel}: ${entry.value}',
                                    color: entry.key.colorFor(context),
                                    tooltip:
                                        'Open ${entry.key.statusLabel} on GitHub',
                                    onTap: () => openGitHub(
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
                          height: _bannerHeight,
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

  List<WatchedIssues> _chartGroups(Set<String> hidden) {
    final snapshot = repo.snapshot?.withoutStatuses(hidden);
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
    required this.maxCount,
    required this.statusOrder,
    required this.onTap,
    this.showCounts = false,
  });

  final WatchedIssues group;
  final int maxCount;
  final Iterable<String> statusOrder;
  final VoidCallback onTap;
  final bool showCounts;

  @override
  State<_MemberBar> createState() => _MemberBarState();
}

class _MemberBarState extends State<_MemberBar> {
  static final _nameWithSurname = RegExp(r'^(.*[a-z])[A-Z][a-z]+$');
  bool _hovered = false;
  bool _pressed = false;

  String _nameThatFits(
    BuildContext context,
    double width,
    TextStyle style,
    String countLabel,
  ) {
    final name = widget.group.watch.name;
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
                    Container(
                      width: constraints.maxWidth * 0.9,
                      height: 1.5,
                      color: dark ? Colors.white38 : const Color(0xffa7b6c9),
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
              height: 18,
              padding: const EdgeInsets.symmetric(horizontal: 5),
              decoration: BoxDecoration(color: color, borderRadius: radius),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    label,
                    maxLines: 1,
                    style: const TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.w400,
                      fontSize: 10,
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

/// One tag on the row and whether it currently counts.
typedef TagRowPill = ({String name, bool enabled});

/// One line of tag pills; a single "All tags" pill when [pills] is null.
/// Turned-off pills are dimmed. Overflowing pills scroll sideways.
class _TagPills extends StatelessWidget {
  const _TagPills({
    required this.pills,
    required this.issues,
    required this.dark,
    required this.onTap,
    required this.onAllTap,
  });

  final List<TagRowPill>? pills;
  final List<GitHubIssue> issues;
  final bool dark;
  final ValueChanged<String>? onTap;
  final VoidCallback? onAllTap;

  @override
  Widget build(BuildContext context) {
    final colors = <String, String>{
      for (final issue in issues) ...issue.labelColors,
    };
    Widget pill(
      String label,
      String? hex,
      bool enabled,
      VoidCallback? tap,
      Key key,
    ) => Padding(
      padding: const EdgeInsets.only(right: 4),
      child: GestureDetector(
        key: key,
        onTap: tap,
        child: MouseRegion(
          cursor: tap == null ? MouseCursor.defer : SystemMouseCursors.click,
          child: Opacity(
            opacity: enabled ? 1 : 0.35,
            child: LabelPill(name: label, hex: hex, dark: dark, fontSize: 10),
          ),
        ),
      ),
    );

    final pills = this.pills;
    return WheelScrollRow(
      key: const ValueKey('tag-pills'),
      child: Row(
        children: [
          if (pills == null)
            pill(
              'All tags',
              null,
              true,
              onAllTap,
              const ValueKey('tag-pill-all'),
            )
          else if (pills.isEmpty)
            pill('No tags', null, true, null, const ValueKey('tag-pill-none'))
          else
            for (final (:name, :enabled) in pills)
              pill(
                name.isEmpty ? 'No labels' : name,
                name.isEmpty ? null : colors[name],
                enabled,
                onTap == null ? null : () => onTap!(name),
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
