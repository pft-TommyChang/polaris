import 'package:flutter/material.dart';

import '../role_teams.dart';
import '../view_settings.dart';

/// Toolbar pill naming whose issues the cards count: RD, QA, PM (issues
/// assigned to someone in that role's teams, Setting → Teams) or All. One
/// click in its menu applies a choice and closes it; the choice is saved.
class RoleFilterButton extends StatelessWidget {
  const RoleFilterButton({
    super.key,
    required this.settings,
    required this.roleTeams,
    required this.countFor,
  });

  final ValueNotifier<ViewSettings> settings;
  final RoleTeams roleTeams;

  /// Open issues for a role (null = All), shown after its name in the menu;
  /// null while unknown.
  final int? Function(TeamRole? role) countFor;

  /// The menu's order.
  static const _roles = [TeamRole.rd, TeamRole.qa, TeamRole.pm, null];

  static String _label(TeamRole? role) => role?.label ?? 'All';

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final selected = settings.value.role;
    final problem = selected == null ? null : roleTeams.error(selected);

    return MenuAnchor(
      // A click outside only closes the menu; it doesn't also press
      // whatever is underneath (a card, a bar, a link).
      consumeOutsideTap: true,
      menuChildren: [
        for (final role in _roles) ...[
          // The roles, then All on its own below a line.
          if (role == null) const Divider(height: 8),
          MenuItemButton(
            key: ValueKey('toolbar-role-${_label(role)}'),
            leadingIcon: SizedBox.square(
              dimension: 18,
              child: Icon(
                role == selected
                    ? Icons.check
                    : role == null
                    ? Icons.select_all
                    : Icons.groups_outlined,
                size: 16,
              ),
            ),
            // Its open issues; a role whose teams can't be read says so.
            trailingIcon: role != null && roleTeams.error(role) != null
                ? Tooltip(
                    message: roleTeams.error(role)!,
                    child: Icon(
                      Icons.error_outline,
                      size: 16,
                      color: scheme.error,
                    ),
                  )
                // Small count on a rounded pill, like GitHub's counters.
                : Container(
                    constraints: const BoxConstraints(minWidth: 20),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 6,
                      vertical: 1,
                    ),
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: scheme.surfaceContainerHighest,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Text(
                      '${countFor(role) ?? '—'}',
                      key: ValueKey('toolbar-role-count-${_label(role)}'),
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        color: scheme.onSurfaceVariant,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ),
            onPressed: () =>
                settings.value = settings.value.copyWith(role: () => role),
            child: Text(
              _label(role),
              style: TextStyle(
                fontWeight: role == selected ? FontWeight.w600 : null,
              ),
            ),
          ),
        ],
      ],
      builder: (context, controller, _) => Tooltip(
        message:
            problem ??
            switch (selected) {
              null => 'Showing everyone’s issues',
              final role => 'Showing issues assigned to ${role.label}',
            },
        child: InkWell(
          key: const ValueKey('toolbar-role-filter'),
          customBorder: const StadiumBorder(),
          onTap: () =>
              controller.isOpen ? controller.close() : controller.open(),
          child: Ink(
            decoration: ShapeDecoration(
              shape: StadiumBorder(
                side: BorderSide(
                  color: problem != null ? scheme.error : scheme.outlineVariant,
                ),
              ),
            ),
            padding: const EdgeInsets.fromLTRB(9, 3, 2, 3),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                // Shrinks (ellipsis) rather than overflow a narrow toolbar.
                Flexible(
                  child: Text(
                    _label(selected),
                    key: const ValueKey('toolbar-role-summary'),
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
    );
  }
}
