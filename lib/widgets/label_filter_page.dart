import 'package:flutter/material.dart';

import '../github_issues.dart';
import 'label_pill.dart';
import 'toast.dart';

/// One row on [LabelFilterPage]. `''` is the "No labels" entry.
typedef TagOption = ({String name, String? color, int? count});

/// Adds a new watch card for the same repo with [labels]; returns an error
/// message, or `null` on success.
typedef AddTagWatch = Future<String?> Function(Set<String>? labels);

/// Removes the repo's other cards for just [label]; returns an error
/// message, or `null` on success.
typedef RemoveTagWatch = Future<String?> Function(String label);

/// Opens the tag list for a card's watch, built from the repo's issues.
void openTagList(
  BuildContext context, {
  required String repository,
  required List<GitHubIssue> issues,
  List<GitHubIssue>? countIn,
  required Set<String>? selected,
  required ValueChanged<Set<String>?> onChanged,
  AddTagWatch? onAddWatch,
  RemoveTagWatch? onRemoveWatch,
  Set<String> carded = const {},
  ValueChanged<String>? onOpenTag,
}) {
  Navigator.of(context).push<void>(
    MaterialPageRoute(
      builder: (_) => LabelFilterPage(
        repository: repository,
        options: Future.value(tagOptionsFor(issues, countIn: countIn)),
        issues: countIn ?? issues,
        selected: selected,
        onChanged: onChanged,
        onAddWatch: onAddWatch,
        onRemoveWatch: onRemoveWatch,
        carded: carded,
        onOpenTag: onOpenTag,
      ),
    ),
  );
}

/// Labels found on [issues], most used first, then "No labels". With
/// [countIn] (e.g. the toolbar role's issues), counts come from those
/// instead: every tag stays listed, 0 where none of them have it.
List<TagOption> tagOptionsFor(
  List<GitHubIssue> issues, {
  List<GitHubIssue>? countIn,
}) {
  final found = <String>{};
  final colors = <String, String>{};
  for (final issue in issues) {
    if (issue.labels.isEmpty) found.add('');
    found.addAll(issue.labels);
    colors.addAll(issue.labelColors);
  }
  final counts = {for (final name in found) name: 0};
  for (final issue in countIn ?? issues) {
    for (final label in issue.labels.isEmpty ? [''] : issue.labels) {
      if (counts.containsKey(label)) counts[label] = counts[label]! + 1;
    }
  }
  final names = counts.keys.where((label) => label.isNotEmpty).toList()
    ..sort((a, b) {
      // Feature tags first, then basic ones (bug, S1, ios…).
      final byKind = (isBasicTag(a) ? 1 : 0).compareTo(isBasicTag(b) ? 1 : 0);
      if (byKind != 0) return byKind;
      final byCount = counts[b]!.compareTo(counts[a]!);
      return byCount == 0
          ? a.toLowerCase().compareTo(b.toLowerCase())
          : byCount;
    });
  if (counts.containsKey('')) names.add('');
  return [
    for (final name in names)
      (name: name, color: colors[name], count: counts[name]),
  ];
}

/// Every tag in a repo with a checkbox, plus Select all / Clear.
/// Each change is reported right away through [onChanged].
class LabelFilterPage extends StatefulWidget {
  const LabelFilterPage({
    super.key,
    required this.repository,
    required this.options,
    required this.selected,
    required this.onChanged,
    this.issues,
    this.onAddWatch,
    this.onRemoveWatch,
    this.carded = const {},
    this.onOpenTag,
  });

  final String repository;
  final Future<List<TagOption>> options;
  final Set<String>? selected;
  final ValueChanged<Set<String>?> onChanged;

  /// Enables each row's + Card button (a new card for just that tag).
  final AddTagWatch? onAddWatch;

  /// ✓ Card pressed: removes that tag's card again.
  final RemoveTagWatch? onRemoveWatch;

  /// Tags that already have a card of their own on this repo (besides the
  /// one whose list this is); their button shows ✓ Card instead.
  final Set<String> carded;

  /// Enables each row's ↗ button: that tag's issues on GitHub (`''`: No
  /// labels), the ones its count counts.
  final ValueChanged<String>? onOpenTag;

  /// When given, the page shows how many of these issues the tags keep.
  final List<GitHubIssue>? issues;

  @override
  State<LabelFilterPage> createState() => _LabelFilterPageState();
}

class _LabelFilterPageState extends State<LabelFilterPage> {
  late Set<String>? _selected = widget.selected;
  late final _carded = {...widget.carded};
  List<TagOption>? _options;
  Object? _error;

  @override
  void initState() {
    super.initState();
    widget.options.then(
      (options) {
        if (!mounted) return;
        // Keep saved tags that no longer appear so they are not lost.
        final known = {for (final option in options) option.name};
        setState(
          () => _options = [
            ...options,
            for (final name in _selected ?? const <String>{})
              if (!known.contains(name)) (name: name, color: null, count: null),
          ],
        );
      },
      onError: (Object error) {
        if (mounted) setState(() => _error = error);
      },
    );
  }

  Set<String> get _all => {for (final option in _options!) option.name};

  /// Changes the draft only; nothing is reported until Apply.
  void _set(Set<String>? selected) {
    final next = selected == null || _all.every(selected.contains)
        ? null
        : selected;
    setState(() => _selected = next);
  }

  /// The ✓ button: hands the checked tags to [LabelFilterPage.onChanged]
  /// and closes the page.
  void _apply() {
    Navigator.of(context).pop();
    widget.onChanged(_selected);
  }

  void _toggle(String label) {
    final next = {..._selected ?? _all};
    if (!next.remove(label)) next.add(label);
    _set(next);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final selected = _selected;
    final options = _options;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Labels'),
        actions: [
          IconButton(
            key: const ValueKey('label-apply'),
            tooltip: 'Apply',
            icon: const Icon(Icons.check),
            // A watch on no tags would always be empty.
            onPressed: options == null || selected?.isEmpty == true
                ? null
                : _apply,
          ),
          const SizedBox(width: 4),
        ],
      ),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 2),
            child: Text(
              widget.repository.split('/').last,
              key: const ValueKey('label-repo'),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
            ),
          ),
          // Select all / Clear as one checkbox: checked = every tag,
          // dash = some, empty = none. Clicking clears a full selection and
          // otherwise selects every tag.
          InkWell(
            key: const ValueKey('label-all'),
            onTap: options == null
                ? null
                : () => _set(selected == null ? {} : null),
            child: Padding(
              // Checkbox centered over the tag rows' checkboxes.
              padding: const EdgeInsets.fromLTRB(0, 0, 8, 0),
              child: Row(
                children: [
                  Checkbox(
                    tristate: true,
                    value: selected == null
                        ? true
                        : selected.isEmpty
                        ? false
                        : null,
                    onChanged: options == null
                        ? null
                        : (_) => _set(selected == null ? {} : null),
                  ),
                  Text(
                    selected == null ? 'Clear all' : 'Select all',
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                ],
              ),
            ),
          ),
          const Divider(height: 1),
          Expanded(
            child: switch ((options, _error)) {
              (_, final Object error) => Center(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Text(
                    error is GitHubFailure
                        ? error.message
                        : 'Unable to load labels.',
                    textAlign: TextAlign.center,
                  ),
                ),
              ),
              (null, _) => const Center(child: CircularProgressIndicator()),
              (final options?, _) => ListTileTheme(
                // Checkbox close to its tag.
                horizontalTitleGap: 4,
                child: ListView(
                  children: [
                    // Features first, then the basic bug tags.
                    for (final (title, basic) in [
                      ('Features', false),
                      ('Basic', true),
                    ])
                      if (options.where(
                            (option) => isBasicTag(option.name) == basic,
                          )
                          case final group when group.isNotEmpty) ...[
                        // A short rule between the two groups.
                        if (basic && options.any((o) => !isBasicTag(o.name)))
                          const Divider(
                            key: ValueKey('tag-section-divider'),
                            height: 12,
                            indent: 16,
                            endIndent: 16,
                          ),
                        _SectionHeader(title: title),
                        for (final option in group)
                          _tile(
                            option,
                            selected?.contains(option.name) ?? true,
                            scheme,
                          ),
                      ],
                  ],
                ),
              ),
            },
          ),
        ],
      ),
    );
  }

  /// The row's + Card button: a new card on this repo for just [label].
  Future<void> _addCard(String label) async {
    final onAddWatch = widget.onAddWatch;
    if (onAddWatch == null) return;
    final toast = toaster(context);
    final error = await onAddWatch({label});
    if (!mounted) return;
    if (error == null) setState(() => _carded.add(label));
    toast(
      error ??
          'Added card: ${widget.repository.split('/').last} · '
              '${label.isEmpty ? 'No labels' : label}',
    );
  }

  /// The row's ✓ Card button: removes the card made for just [label].
  Future<void> _removeCard(String label) async {
    final onRemoveWatch = widget.onRemoveWatch;
    if (onRemoveWatch == null) return;
    final toast = toaster(context);
    final error = await onRemoveWatch(label);
    if (!mounted) return;
    if (error == null) setState(() => _carded.remove(label));
    toast(
      error ??
          'Removed card: ${widget.repository.split('/').last} · '
              '${label.isEmpty ? 'No labels' : label}',
    );
  }

  Widget _tile(TagOption option, bool checked, ColorScheme scheme) {
    final label = option.name;
    return CheckboxListTile(
      key: ValueKey('label-toggle-$label'),
      dense: true,
      // Tight left (checkbox → tag) and right margins for narrow windows.
      contentPadding: const EdgeInsetsDirectional.only(start: 4, end: 8),
      controlAffinity: ListTileControlAffinity.leading,
      value: checked,
      onChanged: (_) => _toggle(label),
      // The tag itself as a pill with its count inside, like Open Issues'
      // tag row; "No labels" a plain gray one.
      title: Align(
        alignment: AlignmentDirectional.centerStart,
        child: LabelPill(
          name: label.isEmpty ? 'No labels' : label,
          hex: label.isEmpty ? null : option.color,
          dark: Theme.of(context).brightness == Brightness.dark,
          fontSize: 12,
          count: option.count,
        ),
      ),
      secondary: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (widget.onOpenTag case final onOpenTag?)
            IconButton(
              key: ValueKey('open-tag-$label'),
              tooltip: 'Open on GitHub',
              icon: const Icon(Icons.open_in_new, size: 15),
              visualDensity: VisualDensity.compact,
              constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
              padding: EdgeInsets.zero,
              onPressed: () => onOpenTag(label),
            ),
          if (widget.onAddWatch != null) ...[
            // A little room between ↗ and the Card button.
            if (widget.onOpenTag != null) const SizedBox(width: 6),
            _CardButton(
              key: ValueKey('add-card-$label'),
              added: _carded.contains(label),
              // ✓ Card toggles the card off again.
              onPressed: _carded.contains(label)
                  ? () => _removeCard(label)
                  : () => _addCard(label),
            ),
          ],
        ],
      ),
    );
  }
}

/// "+Card" on a tag row; "✓Card", filled, once that tag has a card, and
/// pressing it then removes that card.
class _CardButton extends StatelessWidget {
  const _CardButton({super.key, required this.added, required this.onPressed});

  final bool added;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    // Sized to its content: small icon right against the label.
    const style = ButtonStyle(
      // Standard density: on desktop the default compact density would
      // shave the 24 px height down.
      visualDensity: VisualDensity.standard,
      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      minimumSize: WidgetStatePropertyAll(Size(0, 24)),
      padding: WidgetStatePropertyAll(EdgeInsets.symmetric(horizontal: 7)),
      textStyle: WidgetStatePropertyAll(TextStyle(fontSize: 12)),
      // Squarer than the default stadium, apart from the round tag pills.
      shape: WidgetStatePropertyAll(
        RoundedRectangleBorder(
          borderRadius: BorderRadius.all(Radius.circular(6)),
        ),
      ),
    );
    final child = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(added ? Icons.check : Icons.add, size: 12),
        const SizedBox(width: 1),
        const Text('Card'),
      ],
    );
    return added
        ? FilledButton.tonal(style: style, onPressed: onPressed, child: child)
        : OutlinedButton(style: style, onPressed: onPressed, child: child);
  }
}

/// "FEATURES" / "BASIC" above each group of tags.
class _SectionHeader extends StatelessWidget {
  const _SectionHeader({required this.title});

  final String title;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      key: ValueKey('tag-section-$title'),
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 2),
      child: Text(
        title.toUpperCase(),
        style: theme.textTheme.labelSmall?.copyWith(
          color: theme.colorScheme.onSurfaceVariant,
          fontWeight: FontWeight.w600,
          letterSpacing: 0.8,
        ),
      ),
    );
  }
}
