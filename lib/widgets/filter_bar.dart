import 'package:flutter/material.dart';

import '../github_issues.dart';
import 'label_pill.dart';

// The pill filter rows shared by Open Issues and Batch re-assign (Status,
// Tags, People), with GitHub's issue-list colors.

/// Colors from GitHub's issue list (Primer light / dark).
class GitHubPalette {
  const GitHubPalette({
    required this.dark,
    required this.border,
    required this.headerBackground,
    required this.hover,
    required this.text,
    required this.muted,
    required this.open,
    required this.done,
    required this.link,
  });

  factory GitHubPalette.of(BuildContext context) =>
      Theme.of(context).brightness == Brightness.dark
      ? const GitHubPalette(
          dark: true,
          border: Color(0xff3d444d),
          headerBackground: Color(0x0dffffff),
          hover: Color(0x0affffff),
          text: Color(0xfff0f6fc),
          muted: Color(0xff9198a1),
          open: Color(0xff3fb950),
          done: Color(0xffab7df8),
          link: Color(0xff4493f8),
        )
      : const GitHubPalette(
          dark: false,
          border: Color(0xffd1d9e0),
          headerBackground: Color(0xfff6f8fa),
          hover: Color(0xfff6f8fa),
          text: Color(0xff1f2328),
          muted: Color(0xff59636e),
          open: Color(0xff1a7f37),
          done: Color(0xff8250df),
          link: Color(0xff0969da),
        );

  final bool dark;
  final Color border;
  final Color headerBackground;
  final Color hover;
  final Color text;
  final Color muted;
  final Color open;

  /// Closed-as-done purple, as on GitHub.
  final Color done;
  final Color link;
}

/// One choice on a filter row: a status, a tag or a person.
class FilterOption {
  const FilterOption({
    required this.value,
    required this.label,
    this.hex,
    this.count,
    this.leading,
    this.compact = false,
  });

  /// Status, tag name or login; `''` = no status / no labels / unassigned.
  final String value;
  final String label;

  /// Just [leading] and the count, with [label] as a hover tooltip.
  final bool compact;
  final String? hex;
  final int? count;
  final Widget? leading;
}

/// A filter row under the box header (Status, Tags, People): tap a pill to select
/// or unselect it; All / Clear under the title. [selected] `null` means
/// everything.
class FilterBar extends StatelessWidget {
  const FilterBar({
    super.key,
    required this.palette,
    required this.icon,
    required this.title,
    required this.keyName,
    required this.options,
    required this.selected,
    required this.onChanged,
    this.allNone = true,
    this.showTitle = true,
    this.trailing,
  });

  /// The All · None links under the title.
  final bool allNone;

  /// The title's word next to its icon; off leaves just the icon.
  final bool showTitle;

  /// At the row's right end, e.g. a page's own buttons.
  final Widget? trailing;

  final GitHubPalette palette;
  final IconData icon;
  final String title;

  /// Keys: issue-{keyName}-{value}, and issue-{plural}, …-all, …-clear
  /// with plural "tags", "persons", "statuses".
  final String keyName;

  String get _plural => keyName.endsWith('s') ? '${keyName}es' : '${keyName}s';
  final List<FilterOption> options;
  final Set<String>? selected;
  final ValueChanged<Set<String>?> onChanged;

  void _toggle(String tag) {
    final all = {for (final option in options) option.value};
    final next = {...selected ?? all};
    if (!next.remove(tag)) next.add(tag);
    onChanged(all.every(next.contains) ? null : next);
  }

  @override
  Widget build(BuildContext context) {
    final selected = this.selected;
    // Small text links under the title: All / None.
    Widget action(String key, String text, String tip, VoidCallback? onTap) =>
        Tooltip(
          message: tip,
          child: InkWell(
            key: ValueKey(key),
            onTap: onTap,
            borderRadius: BorderRadius.circular(4),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 3, vertical: 1),
              child: Text(
                text,
                style: TextStyle(
                  fontSize: 11,
                  color: onTap == null
                      ? palette.muted.withValues(alpha: 0.4)
                      : palette.link,
                ),
              ),
            ),
          ),
        );
    return Container(
      decoration: BoxDecoration(
        color: palette.headerBackground,
        border: Border(top: BorderSide(color: palette.border)),
      ),
      padding: const EdgeInsets.fromLTRB(14, 5, 10, 5),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Title with All / Clear below it; the pills get the full width.
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                height: 23,
                child: Row(
                  children: [
                    Icon(icon, size: 14, color: palette.muted),
                    if (showTitle) ...[
                      const SizedBox(width: 6),
                      Text(
                        title,
                        style: TextStyle(
                          color: palette.muted,
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              if (allNone)
                Row(
                  children: [
                    action(
                      'issue-$_plural-all',
                      'All',
                      'Select all ${title.toLowerCase()}',
                      selected == null ? null : () => onChanged(null),
                    ),
                    Text('·', style: TextStyle(color: palette.muted)),
                    action(
                      'issue-$_plural-clear',
                      'None',
                      'Unselect all ${title.toLowerCase()}',
                      selected?.isEmpty == true ? null : () => onChanged({}),
                    ),
                  ],
                ),
            ],
          ),
          const SizedBox(width: 10),
          Expanded(
            // Wraps onto more lines when the tags don't fit.
            child: Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Wrap(
                key: ValueKey('issue-$_plural'),
                spacing: 4,
                runSpacing: 4,
                children: [
                  for (final option in options)
                    GestureDetector(
                      key: ValueKey('issue-$keyName-${option.value}'),
                      onTap: () => _toggle(option.value),
                      child: MouseRegion(
                        cursor: SystemMouseCursors.click,
                        child: _Unselected(
                          // Off: gray and faded, so it can't pass for on.
                          off:
                              selected != null &&
                              !selected.contains(option.value),
                          child: Tooltip(
                            message: option.compact ? option.label : '',
                            child: LabelPill(
                              name: option.label,
                              hex: option.hex,
                              dark: palette.dark,
                              fontSize: 11,
                              count: option.count,
                              leading: option.leading,
                              showName: !option.compact,
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
          if (trailing case final trailing?) ...[
            const SizedBox(width: 8),
            trailing,
          ],
        ],
      ),
    );
  }
}

/// A filter pill that is switched off: drained of color and faded, while
/// pills that are on keep their full color.
class _Unselected extends StatelessWidget {
  const _Unselected({required this.off, required this.child});

  final bool off;
  final Widget child;

  // Luminance-weighted grayscale.
  static const _grayscale = ColorFilter.matrix([
    0.2126, 0.7152, 0.0722, 0, 0, //
    0.2126, 0.7152, 0.0722, 0, 0, //
    0.2126, 0.7152, 0.0722, 0, 0, //
    0, 0, 0, 1, 0, //
  ]);

  @override
  Widget build(BuildContext context) => off
      ? Opacity(
          key: const ValueKey('filter-off'),
          opacity: 0.4,
          child: ColorFiltered(colorFilter: _grayscale, child: child),
        )
      : child;
}

/// Assignees on [issues] with their avatars and counts, most issues
/// first; "Unassigned" last.
List<FilterOption> assigneeOptions(
  BuildContext context,
  List<GitHubIssue> issues,
) {
  final counts = <String, int>{};
  final avatars = <String, String>{};
  for (final issue in issues) {
    if (issue.assignees.isEmpty) {
      counts.update('', (count) => count + 1, ifAbsent: () => 1);
    }
    for (final login in issue.assignees) {
      counts.update(login, (count) => count + 1, ifAbsent: () => 1);
    }
    avatars.addAll(issue.assigneeAvatars);
  }
  final logins = counts.keys.where((login) => login.isNotEmpty).toList()
    ..sort((a, b) {
      final byCount = counts[b]!.compareTo(counts[a]!);
      return byCount == 0
          ? a.toLowerCase().compareTo(b.toLowerCase())
          : byCount;
    });
  if (counts.containsKey('')) logins.add('');
  return [
    for (final login in logins)
      FilterOption(
        value: login,
        label: login.isEmpty ? 'Unassigned' : shortLogin(login),
        // People have no color of their own, and a gray pill that is on
        // looks just like one that is off: white when on (dark gray in
        // light mode, where white would vanish), not yet another blue.
        hex: Theme.of(context).brightness == Brightness.dark
            ? 'ffffff'
            : '57606a',
        count: counts[login],
        leading: login.isEmpty
            ? const Icon(Icons.person_off_outlined, size: 13)
            : GitHubAvatar(url: avatars[login], login: login, size: 14),
        // Avatar and count; the name shows on hover.
        compact: true,
      ),
  ];
}

class GitHubAvatar extends StatelessWidget {
  const GitHubAvatar({
    super.key,
    required this.url,
    required this.login,
    this.size = 16,
  });

  final String? url;
  final String login;
  final double size;

  @override
  Widget build(BuildContext context) {
    final fallback = Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      color: Colors.blueGrey,
      child: Text(
        login.isEmpty ? '?' : login[0].toUpperCase(),
        style: TextStyle(color: Colors.white, fontSize: size * 0.55),
      ),
    );
    final source = url;
    return ClipOval(
      child: source == null
          ? fallback
          : Image.network(
              Uri.parse(source)
                  .replace(
                    queryParameters: {
                      ...Uri.parse(source).queryParameters,
                      's': '${(size * 3).round()}',
                    },
                  )
                  .toString(),
              width: size,
              height: size,
              fit: BoxFit.cover,
              errorBuilder: (_, _, _) => fallback,
            ),
    );
  }
}
