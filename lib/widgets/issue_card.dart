import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../github_issues.dart';
import '../issue_monitor.dart';
import 'cursor_tooltip.dart';
import 'status_style.dart';

const _bannerHeight = 38.0;
const _chartHeight = 220.0 - 2 * _bannerHeight;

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
  });

  final WatchedIssues repo;
  final List<IssueWatch> watches;
  final Set<String> hiddenStatuses;
  final bool collapsed;
  final ValueChanged<Uri> onOpenGitHub;
  final VoidCallback onCollapse;
  final void Function(IssueWatch watch, Set<String> hiddenStatuses) onOpenGroup;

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
    final dark = theme.brightness == Brightness.dark;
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
              child: InkWell(
                onTap: () => onOpenGroup(repo.watch, const {}),
                child: SizedBox(
                  height: _bannerHeight,
                  child: Padding(
                    padding: const EdgeInsets.only(left: 12, right: 18),
                    child: Row(
                      children: [
                        const Icon(Icons.folder_outlined, size: 20),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Tooltip(
                            message: repository,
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
                        const SizedBox(width: 12),
                        Tooltip(
                          message: '查看全部 open issues',
                          child: Text(
                            repo.count?.toString() ?? '—',
                            style: const TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
            if (!collapsed)
              Ink(
                color: dark ? null : const Color(0xfff1f4f8),
                child: SizedBox(
                  height: _chartHeight,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(8, 8, 8, 6),
                    child: visible.isEmpty
                        ? Center(
                            child: Text(
                              repo.snapshot == null
                                  ? (repo.error == null
                                        ? '正在讀取 open issues…'
                                        : '無法載入 open issues')
                                  : allHidden
                                  ? '已關閉所有狀態'
                                  : '沒有符合條件的 open issues',
                            ),
                          )
                        : LayoutBuilder(
                            builder: (context, constraints) =>
                                SingleChildScrollView(
                                  scrollDirection: Axis.horizontal,
                                  child: SizedBox(
                                    width: math.max(
                                      constraints.maxWidth,
                                      visible.length * 46.0,
                                    ),
                                    height: constraints.maxHeight,
                                    child: Row(
                                      children: [
                                        for (final group in visible)
                                          Expanded(
                                            child: _MemberBar(
                                              key: ValueKey(group.watch),
                                              group: group,
                                              maxCount: maxCount,
                                              statusOrder: counts.keys,
                                              onTap: () {
                                                final watch = group.watch;
                                                if (watch
                                                        .assignee
                                                        ?.isNotEmpty ==
                                                    true) {
                                                  onOpenGitHub(
                                                    watch.urlWithoutStatuses(
                                                      hiddenInRepo,
                                                    ),
                                                  );
                                                } else {
                                                  onOpenGroup(
                                                    watch,
                                                    hiddenInRepo,
                                                  );
                                                }
                                              },
                                            ),
                                          ),
                                      ],
                                    ),
                                  ),
                                ),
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
                        child: SingleChildScrollView(
                          scrollDirection: Axis.horizontal,
                          child: Row(
                            children: [
                              for (final entry in counts.entries)
                                _StatusTag(
                                  status: entry.key,
                                  count: entry.value,
                                  onTap: () => onOpenGitHub(
                                    IssueWatch(repository, null, entry.key).url,
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ),
                      IconButton(
                        tooltip: collapsed ? '展開成員圖表' : '收合成員圖表',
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
          if (!hidden.contains(watch.status))
            WatchedIssues(
              watch,
              snapshot: snapshot?.forWatch(watch),
              error: repo.error,
            ),
      ];
    }

    final members = <String, List<GitHubIssue>>{};
    for (final issue in snapshot?.issues ?? const <GitHubIssue>[]) {
      final assignees = issue.assignees.isEmpty ? const [''] : issue.assignees;
      for (final assignee in assignees) {
        (members[assignee] ??= []).add(issue);
      }
    }
    return [
      for (final member in members.entries)
        WatchedIssues(
          IssueWatch(repo.watch.repository, member.key),
          snapshot: IssueSnapshot(member.value),
          error: repo.error,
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
  });

  final WatchedIssues group;
  final int maxCount;
  final Iterable<String> statusOrder;
  final VoidCallback onTap;

  @override
  State<_MemberBar> createState() => _MemberBarState();
}

class _MemberBarState extends State<_MemberBar> {
  static final _nameWithSurname = RegExp(r'^(.*[a-z])[A-Z][a-z]+$');
  bool _hovered = false;

  String _nameThatFits(BuildContext context, double width, TextStyle style) {
    final name = widget.group.watch.name;
    final givenName = _nameWithSurname.firstMatch(name)?.group(1);
    if (givenName == null) return name;

    final painter = TextPainter(
      text: TextSpan(
        text: name,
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
    for (final issue in group.snapshot?.issues ?? const <GitHubIssue>[]) {
      counts.update(
        issue.status ?? '',
        (count) => count + 1,
        ifAbsent: () => 1,
      );
    }
    final segments = [
      for (final status in widget.statusOrder)
        if (counts[status] case final count?) (status: status, count: count),
    ];
    final tooltip = [
      if (segments.isNotEmpty)
        segments
            .map((segment) => '${segment.status.statusLabel}: ${segment.count}')
            .join(' · '),
      if (group.error != null)
        count == null ? '讀取失敗' : '上次結果'
      else if (count == null)
        '讀取中'
      else if (segments.isEmpty)
        '沒有符合條件的 Issue',
    ].join('\n');
    const labelStyle = TextStyle(fontWeight: FontWeight.w700, fontSize: 11);

    return CursorTooltip(
      message: tooltip,
      child: InkWell(
        onTap: widget.onTap,
        onHover: (hovered) => setState(() => _hovered = hovered),
        hoverColor: Colors.transparent,
        borderRadius: BorderRadius.circular(7),
        child: Column(
          children: [
            Expanded(
              child: LayoutBuilder(
                builder: (context, constraints) => Stack(
                  alignment: Alignment.bottomCenter,
                  children: [
                    if (count != null && count > 0)
                      AnimatedContainer(
                        duration: const Duration(milliseconds: 260),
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
                                          segment.status.colorFor(context),
                                          dark ? Colors.white : Colors.black,
                                          _hovered ? 0.18 : 0,
                                        )!.withValues(
                                          alpha: group.error == null ? 1 : 0.60,
                                        ),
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
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Flexible(
                    child: LayoutBuilder(
                      builder: (context, constraints) => Text(
                        _nameThatFits(
                          context,
                          constraints.maxWidth,
                          labelStyle,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: labelStyle,
                      ),
                    ),
                  ),
                  const SizedBox(width: 3),
                  Text(count?.toString() ?? '—', style: labelStyle),
                  if (group.error != null)
                    const Padding(
                      padding: EdgeInsets.only(left: 2),
                      child: Icon(Icons.warning_amber_rounded, size: 12),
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

class _StatusTag extends StatelessWidget {
  const _StatusTag({
    required this.status,
    required this.count,
    required this.onTap,
  });

  final String status;
  final int count;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    const radius = BorderRadius.all(Radius.circular(4));
    final label = status.statusLabel;

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 2),
      child: Tooltip(
        message: '在 GitHub 開啟 $label',
        child: Semantics(
          button: true,
          child: InkWell(
            borderRadius: radius,
            onTap: onTap,
            child: Ink(
              height: 18,
              padding: const EdgeInsets.symmetric(horizontal: 5),
              decoration: BoxDecoration(
                color: status.colorFor(context),
                borderRadius: radius,
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    '$label $count',
                    maxLines: 1,
                    style: const TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.w400,
                      fontSize: 10,
                    ),
                  ),
                  const SizedBox(width: 3),
                  const Icon(Icons.north_east, color: Colors.white, size: 9),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
