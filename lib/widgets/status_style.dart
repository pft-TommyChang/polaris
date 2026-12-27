import 'package:flutter/material.dart';

import '../github_issues.dart';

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

  /// Severity tag color, matching Sirius' S1 / BR / Review tag colors.
  Color severityTagColor(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return switch (this) {
      'S1' => dark ? Colors.red.shade900 : const Color(0xffc94c4c),
      'S2' => dark ? Colors.blue.shade900 : const Color(0xff4e7fc5),
      _ => dark ? Colors.green.shade900 : const Color(0xff4f8d57),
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

/// Toolbar dropdown listing every status with a checkbox. The menu stays
/// open while toggling so several statuses can be changed at once.
class StatusFilterMenu extends StatelessWidget {
  const StatusFilterMenu({
    super.key,
    required this.statuses,
    required this.hidden,
    required this.countFor,
    required this.onToggle,
  });

  final Iterable<String> statuses;
  final Set<String> hidden;
  final int? Function(String status) countFor;
  final ValueChanged<String> onToggle;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final shown = [
      for (final status in statuses)
        if (!hidden.contains(status)) status.statusLabel,
    ];
    final summary = hidden.isEmpty
        ? 'All statuses'
        : shown.isEmpty
        ? 'No statuses'
        : shown.join(', ');
    const textStyle = TextStyle(fontWeight: FontWeight.w600, fontSize: 12);

    return MenuAnchor(
      menuChildren: [
        for (final status in statuses)
          CheckboxMenuButton(
            key: ValueKey('status-toggle-$status'),
            value: !hidden.contains(status),
            closeOnActivate: false,
            onChanged: (_) => onToggle(status),
            child: ConstrainedBox(
              constraints: const BoxConstraints(minWidth: 120),
              child: Row(
                children: [
                  Expanded(child: Text(status.statusLabel)),
                  const SizedBox(width: 16),
                  Text(
                    countFor(status)?.toString() ?? '—',
                    style: TextStyle(color: scheme.onSurfaceVariant),
                  ),
                ],
              ),
            ),
          ),
      ],
      // Described for screen readers only; no hover popup.
      builder: (context, controller, _) => Semantics(
        tooltip: 'Filter statuses',
        child: InkWell(
          key: const ValueKey('status-filter'),
          customBorder: const StadiumBorder(),
          onTap: () =>
              controller.isOpen ? controller.close() : controller.open(),
          child: Ink(
            decoration: ShapeDecoration(
              shape: StadiumBorder(
                side: BorderSide(
                  color: hidden.isEmpty
                      ? scheme.outlineVariant
                      : scheme.onSurfaceVariant,
                ),
              ),
            ),
            padding: const EdgeInsets.fromLTRB(10, 5, 6, 5),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  hidden.isEmpty ? Icons.filter_list : Icons.filter_list_alt,
                  size: 16,
                ),
                const SizedBox(width: 6),
                Flexible(
                  child: Text(
                    summary,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: textStyle,
                  ),
                ),
                const Icon(Icons.arrow_drop_down, size: 20),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
