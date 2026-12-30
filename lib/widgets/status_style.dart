import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'label_pill.dart';

extension StatusStyle on String {
  /// Status color, matching Sirius' `other` tags (PM / QA / RD).
  Color colorFor(BuildContext context) =>
      Theme.of(context).brightness == Brightness.dark
      ? Colors.blueGrey.shade900
      : const Color(0xff97a7b5);

  /// Severity color, matching Sirius' P1/P2/P3 chart colors.
  Color severityColor(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return switch (this) {
      'S1' => dark ? const Color(0xffa5555e) : const Color(0xffe2a5ad),
      'S2' => dark ? const Color(0xff5985a3) : const Color(0xffa2c3db),
      _ => dark ? const Color(0xff7d9348) : const Color(0xffb8cb8b),
    };
  }

  /// Severity tag color: the chart's own S1 / S2 / S3 colors, so the tags
  /// and the bars match.
  Color severityTagColor(BuildContext context) => severityColor(context);

  /// Pill color (hex, no `#`) on the Open Issues Status row, after GitHub
  /// Projects' usual status colors; gray for none or a custom status.
  String get statusHex => switch (toLowerCase()) {
    'backlog' => '1f6feb',
    'todo' => '2da44e',
    'in progress' => 'd4a72c',
    'in review' => 'fb8f44',
    'done' => '8250df',
    _ => '8b949e',
  };

  IconData get icon => switch (this) {
    'Todo' => Icons.check_box_outline_blank,
    'In review' => Icons.rate_review_outlined,
    'In progress' => Icons.timelapse,
    'Done' => Icons.check_circle_outline,
    _ => Icons.flag_outlined,
  };
}

/// The statuses of a GitHub project, in its order; Setting → Status lists
/// them even before any issue has them.
const projectStatuses = [
  'Draft',
  'Backlog',
  'Todo',
  'In progress',
  'In review',
];

/// Which statuses the cards show (Setting → Status). Until the user picks,
/// every status is shown.
class StatusFilter extends ChangeNotifier {
  StatusFilter(this._hidden, {required this.onChanged});

  /// The statuses to offer, from those [found] on issues: every project
  /// status in GitHub's order, then any others, "no status" (`''`) last.
  /// A repo's own spelling ("In Progress") wins so the filter matches it.
  static Set<String> choices(Set<String> found) {
    String? spelled(String name) =>
        found.where((s) => s.toLowerCase() == name.toLowerCase()).firstOrNull;
    return {
      for (final name in projectStatuses) spelled(name) ?? name,
      ...found.where((s) => s.isNotEmpty),
      if (found.contains('')) '',
    };
  }

  /// Hidden statuses as saved; null = never chosen.
  Set<String>? _hidden;

  /// Called with the full hidden set after every change, to save it.
  final ValueChanged<Set<String>> onChanged;

  /// The hidden ones among [statuses].
  Set<String> hiddenAmong(Set<String> statuses) =>
      _hidden?.intersection(statuses) ?? <String>{};

  /// Every status shown again, as before any was picked (Setting → About
  /// → Reset to Defaults).
  void showAll() {
    if (_hidden?.isEmpty ?? true) return;
    _hidden = {};
    notifyListeners();
    onChanged({});
  }

  void toggle(String status, Set<String> statuses) {
    final hidden = {..._hidden ?? hiddenAmong(statuses)};
    if (!hidden.remove(status)) hidden.add(status);
    _hidden = hidden;
    notifyListeners();
    onChanged({...hidden});
  }
}

/// An issue's project status drawn the way GitHub's issue list does: a
/// ring that fills as work progresses (Draft dashed, Backlog dotted, Todo ¼,
/// In progress ½, In review ¾, Done a check). No status, or one GitHub
/// doesn't ship, shows the plain open-issue icon. Colored like the
/// status' tag ([StatusStyle.statusHex]).
class GitHubStatusIcon extends StatelessWidget {
  const GitHubStatusIcon({
    super.key,
    required this.status,
    this.size = 16,
    this.color,
  });

  final String? status;
  final double size;

  /// Inside a tag, its text color ([LabelPill.foregroundFor]); otherwise
  /// the tag's color.
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final kind = switch (status?.toLowerCase()) {
      'draft' => _StatusKind.draft,
      'todo' => _StatusKind.todo,
      'in progress' => _StatusKind.inProgress,
      'in review' => _StatusKind.inReview,
      'done' => _StatusKind.done,
      _ => _StatusKind.open, // Backlog, none, or a custom status
    };
    final color =
        this.color ??
        LabelPill.iconColorFor(
          (status ?? '').statusHex,
          dark: Theme.of(context).brightness == Brightness.dark,
        );
    return SizedBox.square(
      key: ValueKey('status-icon-${kind.name}'),
      dimension: size,
      child: FittedBox(
        child: SizedBox.square(
          dimension: 16,
          child: CustomPaint(painter: _StatusPainter(kind, color)),
        ),
      ),
    );
  }
}

enum _StatusKind { open, draft, todo, inProgress, inReview, done }

class _StatusPainter extends CustomPainter {
  const _StatusPainter(this.kind, this.color);

  final _StatusKind kind;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final ring = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5;
    final fill = Paint()..color = color;
    const radius = 6.5;

    if (kind == _StatusKind.draft) {
      // Dashed ring: 12 short arcs.
      const dashes = 12;
      const sweep = 2 * math.pi / dashes;
      for (var i = 0; i < dashes; i++) {
        canvas.drawArc(
          Rect.fromCircle(center: center, radius: radius),
          i * sweep,
          sweep * 0.55,
          false,
          ring,
        );
      }
      return;
    }
    canvas.drawCircle(center, radius, ring);
    switch (kind) {
      case _StatusKind.open:
        canvas.drawCircle(center, 1.6, fill);
      case _StatusKind.todo || _StatusKind.inProgress || _StatusKind.inReview:
        final fraction = switch (kind) {
          _StatusKind.todo => 0.25,
          _StatusKind.inProgress => 0.5,
          _ => 0.75,
        };
        canvas.drawArc(
          Rect.fromCircle(center: center, radius: 3.6),
          -math.pi / 2,
          2 * math.pi * fraction,
          true,
          fill,
        );
      case _StatusKind.done:
        final check = Path()
          ..moveTo(center.dx - 3, center.dy)
          ..lineTo(center.dx - 0.8, center.dy + 2.2)
          ..lineTo(center.dx + 3.2, center.dy - 2.2);
        canvas.drawPath(
          check,
          Paint()
            ..color = color
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.6
            ..strokeCap = StrokeCap.round
            ..strokeJoin = StrokeJoin.round,
        );
      case _StatusKind.draft:
        break;
    }
  }

  @override
  bool shouldRepaint(_StatusPainter old) =>
      old.kind != kind || old.color != color;
}
