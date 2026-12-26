import 'package:flutter/material.dart';

import '../github_issues.dart';

extension StatusStyle on String {
  Color colorFor(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return switch (this) {
      'Todo' => dark ? const Color(0xff5985a3) : const Color(0xff37678d),
      'In review' => dark ? const Color(0xff4f8d57) : const Color(0xff397346),
      'In progress' => dark ? const Color(0xff8e679e) : const Color(0xff764487),
      'Done' => dark ? const Color(0xff675e9c) : const Color(0xff58458c),
      _ => dark ? const Color(0xff53606d) : const Color(0xff56657a),
    };
  }

  IconData get icon => switch (this) {
    'Todo' => Icons.check_box_outline_blank,
    'In review' => Icons.rate_review_outlined,
    'In progress' => Icons.timelapse,
    'Done' => Icons.check_circle_outline,
    _ => Icons.flag_outlined,
  };
}

class StatusPill extends StatelessWidget {
  const StatusPill.toggle({
    super.key,
    required this.status,
    required this.count,
    required this.enabled,
    required this.onTap,
  });

  final String status;
  final int? count;
  final bool enabled;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final color = status.colorFor(context);
    final foreground = enabled ? scheme.onSurface : scheme.onSurfaceVariant;
    final shape = StadiumBorder(
      side: BorderSide(
        color: enabled ? color : scheme.outlineVariant,
        width: enabled ? 1.4 : 1,
      ),
    );
    final textStyle = TextStyle(
      color: foreground,
      fontWeight: FontWeight.w600,
      fontSize: 12,
    );
    final label = status.statusLabel;
    final countLabel = count?.toString() ?? '—';

    return Padding(
      padding: const EdgeInsets.only(right: 6),
      child: Tooltip(
        message: '${enabled ? 'Hide' : 'Show'} $label',
        child: Semantics(
          button: true,
          toggled: enabled,
          child: InkWell(
            customBorder: shape,
            onTap: onTap,
            child: Ink(
              decoration: ShapeDecoration(
                shape: shape,
                color: enabled
                    ? color.withValues(alpha: 0.16)
                    : Colors.transparent,
              ),
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(label, style: textStyle),
                  const SizedBox(width: 5),
                  DecoratedBox(
                    decoration: ShapeDecoration(
                      color: enabled
                          ? color.withValues(alpha: 0.26)
                          : foreground.withValues(alpha: 0.09),
                      shape: const StadiumBorder(),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 5,
                        vertical: 1,
                      ),
                      child: Text(countLabel, style: textStyle),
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
