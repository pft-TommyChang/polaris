import 'package:flutter/material.dart';

import '../my_work.dart';

/// The account pill's counters: an icon and a number per [WorkKind], with a
/// red dot on the icon while it has new items. Tapping one opens its items
/// on GitHub and clears the dot.
class WorkCounters extends StatelessWidget {
  const WorkCounters({super.key, required this.work, required this.onOpen});

  final MyWork work;
  final ValueChanged<WorkKind> onOpen;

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
            _Counter(
              key: ValueKey('work-${kind.name}'),
              kind: kind,
              count: work.count(kind),
              unseen: work.hasNew(kind),
              color: colorOf(kind, brightness),
              onTap: () => onOpen(kind),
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
                SizedBox.square(
                  dimension: iconSize,
                  child: Stack(
                    clipBehavior: Clip.none,
                    children: [
                      icon,
                      if (unseen)
                        Positioned(
                          key: ValueKey('work-${kind.name}-dot'),
                          right: -2.5,
                          top: -2.5,
                          child: Container(
                            width: 6.5,
                            height: 6.5,
                            decoration: BoxDecoration(
                              color: const Color(0xffff3b30),
                              shape: BoxShape.circle,
                              border: Border.all(
                                color: scheme.surface,
                                width: 1,
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(width: 3),
                Text(
                  count == null ? '–' : '$count',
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

/// [kind]'s mark: GitHub's open-issue ring, or its pull-request icon.
class WorkIcon extends StatelessWidget {
  const WorkIcon(this.kind, {super.key, required this.color, this.size = 13});

  final WorkKind kind;
  final Color color;
  final double size;

  @override
  Widget build(BuildContext context) => kind == WorkKind.assignedIssues
      ? Icon(Icons.adjust, size: size, color: color)
      : CustomPaint(
          size: Size.square(size),
          painter: PullRequestIconPainter(color),
        );
}

/// GitHub's "pull request" mark: a branch on the left, and on the right a
/// line curving back to it with an arrow.
class PullRequestIconPainter extends CustomPainter {
  const PullRequestIconPainter(this.color);

  final Color color;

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
    // Right: ring, up the line, round the corner back toward the branch.
    canvas.drawCircle(const Offset(12, 12.75), 1.9, stroke);
    canvas.drawPath(
      Path()
        ..moveTo(12, 10.85)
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
      oldDelegate.color != color;
}
