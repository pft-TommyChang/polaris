import 'dart:math';

import 'package:flutter/material.dart';

import '../my_work.dart';

/// The account pill's counters: an icon and a number per [WorkKind], with a
/// red dot off the icon's top-right while it has new items. Tapping one opens its items
/// on GitHub and clears the dot.
///
/// After them, always: an @ and how many unread @mentions (red dot while
/// there are some); it opens their list, and opening one marks it read.
class WorkCounters extends StatelessWidget {
  const WorkCounters({
    super.key,
    required this.work,
    required this.onOpen,
    this.shown = const {...WorkKind.values},
    this.showMentions = true,
    this.onOpenMention,
    this.onMarkAllMentionsRead,
    this.onOpenAllMentions,
  });

  final MyWork work;
  final ValueChanged<WorkKind> onOpen;

  /// Which counters show (Setting → Menu Bar, the menu bar item alike).
  final Set<WorkKind> shown;

  /// Whether the @ shows (Setting → Menu Bar → Mentions).
  final bool showMentions;
  final ValueChanged<Mention>? onOpenMention;
  final VoidCallback? onMarkAllMentionsRead;

  /// GitHub's notifications page, filtered to mentions.
  final VoidCallback? onOpenAllMentions;

  /// The @ counter's color: GitHub's purple, light and dark.
  static Color mentionColor(Brightness brightness) =>
      brightness == Brightness.dark
      ? const Color(0xffab7df8)
      : const Color(0xff8250df);

  /// GitHub's colors for each kind, light and dark.
  static Color colorOf(WorkKind kind, Brightness brightness) {
    final dark = brightness == Brightness.dark;
    return switch (kind) {
      WorkKind.assignedIssues =>
        dark ? const Color(0xff3fb950) : const Color(0xff1a7f37),
      WorkKind.actionPrs =>
        dark ? const Color(0xfff0883e) : const Color(0xffbc4c00),
      WorkKind.createdPrs =>
        dark ? const Color(0xff4493f8) : const Color(0xff0969da),
    };
  }

  @override
  Widget build(BuildContext context) {
    final brightness = Theme.of(context).brightness;
    return ListenableBuilder(
      listenable: work,
      builder: (context, _) => Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final kind in WorkKind.values)
            if (shown.contains(kind))
              _Counter(
                key: ValueKey('work-${kind.name}'),
                kind: kind,
                count: work.count(kind),
                unseen: work.hasNew(kind),
                color: colorOf(kind, brightness),
                onTap: () => onOpen(kind),
              ),
          if (showMentions)
            _MentionsCounter(
              key: const ValueKey('work-mentions'),
              mentions: work.mentions,
              loaded: work.mentionsLoaded,
              color: mentionColor(brightness),
              onOpen: (mention) => onOpenMention?.call(mention),
              onMarkAllRead: () => onMarkAllMentionsRead?.call(),
              onOpenAll: () => onOpenAllMentions?.call(),
            ),
        ],
      ),
    );
  }
}

class _Counter extends StatelessWidget {
  const _Counter({
    super.key,
    required this.kind,
    required this.count,
    required this.unseen,
    required this.color,
    required this.onTap,
  });

  final WorkKind kind;
  final int? count;
  final bool unseen;
  final Color color;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    const iconSize = 13.0;
    final icon = WorkIcon(kind, color: color, size: iconSize);
    // Hover names what the icon counts.
    return Tooltip(
      message: kind.title,
      excludeFromSemantics: true,
      child: Semantics(
        label:
            '${kind.title}: ${count ?? 'loading'}'
            '${unseen ? ', new' : ''}',
        button: true,
        excludeSemantics: true,
        child: InkWell(
          borderRadius: BorderRadius.circular(8),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                // The dot sits off the icon's top-right corner, over the
                // padding: clear of the icon, and the row doesn't shift.
                SizedBox.square(
                  dimension: iconSize,
                  child: Stack(
                    clipBehavior: Clip.none,
                    children: [
                      icon,
                      if (unseen)
                        Positioned(
                          key: ValueKey('work-${kind.name}-dot'),
                          right: -3,
                          top: -2.5,
                          child: Container(
                            width: 5,
                            height: 5,
                            decoration: const BoxDecoration(
                              color: Color(0xffff3b30),
                              shape: BoxShape.circle,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(width: 3),
                // Fixed size: a bigger count makes the row wider, never
                // smaller text.
                Text(
                  count == null ? '–' : '$count',
                  maxLines: 1,
                  softWrap: false,
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w500,
                    color: count == null ? scheme.onSurfaceVariant : null,
                    fontFeatures: const [FontFeature.tabularFigures()],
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

/// The @ counter: unread mentions, 0 too (the red dot while there are some);
/// a click lists them, newest first.
class _MentionsCounter extends StatefulWidget {
  const _MentionsCounter({
    super.key,
    required this.mentions,
    required this.loaded,
    required this.color,
    required this.onOpen,
    required this.onMarkAllRead,
    required this.onOpenAll,
  });

  final List<Mention> mentions;

  /// False until the notifications are read: – instead of a count.
  final bool loaded;
  final Color color;
  final ValueChanged<Mention> onOpen;
  final VoidCallback onMarkAllRead;
  final VoidCallback onOpenAll;

  @override
  State<_MentionsCounter> createState() => _MentionsCounterState();
}

class _MentionsCounterState extends State<_MentionsCounter> {
  final _scroll = ScrollController();

  /// How far left the list opens from the @, so it ends inside the window.
  double _shift = 0;

  /// Space kept between the list and the window's edges.
  static const _margin = 8.0;

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  /// The list's width: up to 400, never wider than the window allows.
  double _width(Size window) => min(400.0, window.width - 2 * _margin);

  void _toggle(MenuController controller) {
    if (controller.isOpen) return controller.close();
    final window = MediaQuery.sizeOf(context);
    final left = (context.findRenderObject()! as RenderBox)
        .localToGlobal(Offset.zero)
        .dx;
    final overflow = left + _width(window) + _margin - window.width;
    setState(() => _shift = overflow > 0 ? -overflow : 0);
    controller.open();
  }

  @override
  Widget build(BuildContext context) {
    final mentions = widget.mentions;
    final color = widget.color;
    final scheme = Theme.of(context).colorScheme;
    const iconSize = 13.0;
    // Fits the window: never wider than it, and taller lists scroll above
    // the two actions, which always show.
    final window = MediaQuery.sizeOf(context);
    final width = _width(window);
    final listHeight = (window.height - 200).clamp(96.0, 480.0);
    const padding = EdgeInsets.symmetric(horizontal: 12, vertical: 6);
    return MenuAnchor(
      consumeOutsideTap: true,
      alignmentOffset: Offset(_shift, 0),
      style: const MenuStyle(
        padding: WidgetStatePropertyAll(EdgeInsets.symmetric(vertical: 8)),
      ),
      menuChildren: [
        if (mentions.isEmpty)
          SizedBox(
            width: width,
            child: MenuItemButton(
              key: const ValueKey('mentions-none'),
              leadingIcon: const Icon(Icons.done, size: 16),
              child: Text(
                widget.loaded ? 'No unread mentions' : 'Loading mentions…',
              ),
            ),
          )
        else
          SizedBox(
            key: const ValueKey('mentions-list'),
            width: width,
            child: ConstrainedBox(
              constraints: BoxConstraints(maxHeight: listHeight),
              child: Scrollbar(
                controller: _scroll,
                child: SingleChildScrollView(
                  controller: _scroll,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      for (final mention in mentions)
                        MenuItemButton(
                          key: ValueKey('mention-${mention.id}'),
                          style: MenuItemButton.styleFrom(padding: padding),
                          onPressed: () => widget.onOpen(mention),
                          child: _MentionRow(
                            mention: mention,
                            color: color,
                            width: width - padding.horizontal,
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        const Divider(height: 8),
        if (mentions.isNotEmpty)
          MenuItemButton(
            key: const ValueKey('mentions-mark-all-read'),
            leadingIcon: const Icon(Icons.done_all, size: 16),
            onPressed: widget.onMarkAllRead,
            child: const Text('Mark All as Read'),
          ),
        MenuItemButton(
          key: const ValueKey('mentions-open-all'),
          leadingIcon: const Icon(Icons.open_in_new, size: 16),
          onPressed: widget.onOpenAll,
          child: const Text('Open Mentions on GitHub'),
        ),
      ],
      builder: (context, controller, _) => Tooltip(
        message: 'Mentions',
        excludeFromSemantics: true,
        child: Semantics(
          label:
              'Mentions: ${widget.loaded ? mentions.length : 'loading'}'
              '${mentions.isNotEmpty ? ', new' : ''}',
          button: true,
          excludeSemantics: true,
          child: InkWell(
            borderRadius: BorderRadius.circular(8),
            onTap: () => _toggle(controller),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  SizedBox.square(
                    dimension: iconSize,
                    child: Stack(
                      clipBehavior: Clip.none,
                      children: [
                        Icon(
                          Icons.alternate_email,
                          size: iconSize,
                          color: color,
                        ),
                        // Red dot only while some are unread.
                        if (mentions.isNotEmpty)
                          Positioned(
                            key: const ValueKey('work-mentions-dot'),
                            right: -3,
                            top: -2.5,
                            child: Container(
                              width: 5,
                              height: 5,
                              decoration: const BoxDecoration(
                                color: Color(0xffff3b30),
                                shape: BoxShape.circle,
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 3),
                  Text(
                    widget.loaded ? '${mentions.length}' : '–',
                    maxLines: 1,
                    softWrap: false,
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w500,
                      color: widget.loaded ? null : scheme.onSurfaceVariant,
                      fontFeatures: const [FontFeature.tabularFigures()],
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

/// One mention in the list: where and when, its title (up to two lines),
/// then who said what last.
class _MentionRow extends StatelessWidget {
  const _MentionRow({
    required this.mention,
    required this.color,
    required this.width,
  });

  final Mention mention;
  final Color color;
  final double width;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final comment = mention.comment;
    final snippet = comment?.body
        .replaceAll(RegExp(r'<!--.*?-->', dotAll: true), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    final detail = [
      if (mention.isTeam) 'Team',
      if (comment != null && comment.author.isNotEmpty) '@${comment.author}',
      if (snippet != null && snippet.isNotEmpty) snippet,
    ].join(' · ');
    return SizedBox(
      width: width,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  mention.place,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: color,
                  ),
                ),
              ),
              const SizedBox(width: 6),
              Text(
                _ago(mention.thread.updatedAt),
                style: TextStyle(fontSize: 11, color: scheme.onSurfaceVariant),
              ),
            ],
          ),
          const SizedBox(height: 1),
          Text(
            mention.thread.title,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              height: 1.3,
            ),
          ),
          if (detail.isNotEmpty) ...[
            const SizedBox(height: 2),
            Text(
              detail,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 11, color: scheme.onSurfaceVariant),
            ),
          ],
        ],
      ),
    );
  }

  static String _ago(DateTime time) {
    final elapsed = DateTime.now().difference(time);
    if (elapsed.inMinutes < 1) return 'now';
    if (elapsed.inHours < 1) return '${elapsed.inMinutes}m';
    if (elapsed.inDays < 1) return '${elapsed.inHours}h';
    return '${elapsed.inDays}d';
  }
}

/// [kind]'s mark: GitHub's open-issue ring, its pull-request icon for PRs
/// waiting on me, or that icon with a "+" for mine.
class WorkIcon extends StatelessWidget {
  const WorkIcon(this.kind, {super.key, required this.color, this.size = 13});

  final WorkKind kind;
  final Color color;
  final double size;

  /// The PR marks fill their square edge to edge; the issue ring has
  /// padding. Scaled down this much they look the same size.
  static const _prScale = 0.92;

  @override
  Widget build(BuildContext context) => switch (kind) {
    WorkKind.assignedIssues => Icon(Icons.adjust, size: size, color: color),
    WorkKind.actionPrs => _pr(PullRequestIconPainter(color)),
    // A PR mark with a "+" for the ring: PRs I opened.
    WorkKind.createdPrs => _pr(PullRequestIconPainter(color, created: true)),
  };

  Widget _pr(CustomPainter painter) => SizedBox.square(
    dimension: size,
    child: Center(
      child: CustomPaint(size: Size.square(size * _prScale), painter: painter),
    ),
  );
}

/// GitHub's "pull request" mark: a branch on the left, and on the right a
/// line curving back to it with an arrow.
class PullRequestIconPainter extends CustomPainter {
  const PullRequestIconPainter(this.color, {this.created = false});

  final Color color;

  /// A "+" instead of the bottom-right ring: a new PR (Created PRs).
  final bool created;

  @override
  void paint(Canvas canvas, Size size) {
    // Drawn on a 16 × 16 grid.
    canvas.scale(size.width / 16, size.height / 16);
    final stroke = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    // Left branch: two rings joined by a line.
    canvas.drawCircle(const Offset(4, 3.25), 1.9, stroke);
    canvas.drawCircle(const Offset(4, 12.75), 1.9, stroke);
    canvas.drawLine(const Offset(4, 5.15), const Offset(4, 10.85), stroke);
    // Right: ring (or "+"), up the line, round the corner back toward the
    // branch.
    if (created) {
      canvas
        ..drawLine(const Offset(12, 10.5), const Offset(12, 15), stroke)
        ..drawLine(
          const Offset(9.75, 12.75),
          const Offset(14.25, 12.75),
          stroke,
        );
    } else {
      canvas.drawCircle(const Offset(12, 12.75), 1.9, stroke);
    }
    canvas.drawPath(
      Path()
        ..moveTo(12, created ? 8.5 : 10.85)
        ..lineTo(12, 6)
        ..quadraticBezierTo(12, 3.25, 9.25, 3.25)
        ..lineTo(7.5, 3.25),
      stroke,
    );
    // Arrow head.
    canvas.drawPath(
      Path()
        ..moveTo(9.5, 1.25)
        ..lineTo(7.5, 3.25)
        ..lineTo(9.5, 5.25),
      stroke,
    );
  }

  @override
  bool shouldRepaint(PullRequestIconPainter oldDelegate) =>
      oldDelegate.color != color || oldDelegate.created != created;
}
