import 'package:flutter/material.dart';

import '../issue_monitor.dart';
import 'status_style.dart';

/// Toolbar shortcut to Setting → Status: a small pill naming what the cards
/// show ("RD", "QA", "All" or the statuses), opening a menu with the RD / QA
/// presets and a checkbox per status. Same filter, so both stay in sync.
class StatusFilterButton extends StatelessWidget {
  const StatusFilterButton({
    super.key,
    required this.monitor,
    required this.filter,
  });

  final IssueMonitor monitor;
  final StatusFilter filter;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final statuses = StatusFilter.choices(monitor.statuses);
    final hidden = filter.hiddenAmong(statuses);
    final preset = filter.presetAmong(statuses);
    final shown = [
      for (final status in statuses)
        if (!hidden.contains(status)) status.isEmpty ? 'No status' : status,
    ];
    // RD / QA / All by name; any other mix is just a funnel icon (its
    // statuses are in the tooltip), so the pill never shows cut-off text.
    final summary = preset ?? (hidden.isEmpty ? 'All' : null);
    final tooltip = summary != null
        ? 'Statuses shown on the cards'
        : shown.isEmpty
        ? 'No statuses shown'
        : 'Showing ${shown.join(', ')}';

    return MenuAnchor(
      // A click outside only closes the menu; it doesn't also press
      // whatever is underneath (a card, a bar, a link).
      consumeOutsideTap: true,
      menuChildren: [
        // RD / QA / All: one click applies it and closes the menu (the
        // per-status checkboxes below stay open for several changes).
        for (final (name, chosen, icon) in [
          for (final MapEntry(key: team, value: presetStatuses)
              in StatusFilter.presets.entries)
            (team, presetStatuses, Icons.groups_outlined),
          ('All', statuses, Icons.select_all),
        ])
          MenuItemButton(
            key: ValueKey('toolbar-preset-$name'),
            leadingIcon: SizedBox.square(
              dimension: 18,
              child: Icon(name == summary ? Icons.check : icon, size: 16),
            ),
            onPressed: () => filter.apply(chosen, statuses),
            child: Text(
              name,
              style: TextStyle(
                fontWeight: name == summary ? FontWeight.w600 : null,
              ),
            ),
          ),
        const Divider(height: 8),
        for (final status in statuses)
          CheckboxMenuButton(
            key: ValueKey('toolbar-status-$status'),
            value: !hidden.contains(status),
            closeOnActivate: false,
            onChanged: (_) => filter.toggle(status, statuses),
            child: ConstrainedBox(
              constraints: const BoxConstraints(minWidth: 150),
              child: Row(
                children: [
                  GitHubStatusIcon(status: status, size: 14),
                  const SizedBox(width: 8),
                  Expanded(child: Text(status.isEmpty ? 'No status' : status)),
                  const SizedBox(width: 16),
                  Text(
                    '${monitor.countFor(status) ?? '—'}',
                    style: TextStyle(color: scheme.onSurfaceVariant),
                  ),
                ],
              ),
            ),
          ),
      ],
      // Capped so a long custom mix can't crowd out the account.
      builder: (context, controller, _) => ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 140),
        child: Tooltip(
          message: tooltip,
          child: InkWell(
            key: const ValueKey('toolbar-status-filter'),
            customBorder: const StadiumBorder(),
            onTap: () =>
                controller.isOpen ? controller.close() : controller.open(),
            child: Ink(
              decoration: ShapeDecoration(
                shape: StadiumBorder(
                  side: BorderSide(color: scheme.outlineVariant),
                ),
              ),
              padding: const EdgeInsets.fromLTRB(9, 3, 2, 3),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (summary == null)
                    const Icon(
                      Icons.filter_alt,
                      key: ValueKey('toolbar-status-custom'),
                      size: 15,
                    )
                  else
                    Flexible(
                      child: Text(
                        summary,
                        key: const ValueKey('toolbar-status-summary'),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  const Icon(Icons.arrow_drop_down, size: 18),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
