import 'package:flutter/material.dart';

import '../github_issues.dart';
import 'toast.dart';

/// One row on [LabelFilterPage]. `''` is the "No labels" entry.
typedef TagOption = ({String name, String? color, int? count});

/// Adds a new watch card for the same repo with [labels]; returns an error
/// message, or `null` on success.
typedef AddTagWatch = Future<String?> Function(Set<String>? labels);

/// Opens the tag list for a card's watch, built from the repo's issues.
void openTagList(
  BuildContext context, {
  required String repository,
  required List<GitHubIssue> issues,
  required Set<String>? selected,
  required ValueChanged<Set<String>?> onChanged,
  AddTagWatch? onAddWatch,
  Set<String> carded = const {},
}) {
  Navigator.of(context).push<void>(
    MaterialPageRoute(
      builder: (_) => LabelFilterPage(
        repository: repository,
        options: Future.value(tagOptionsFor(issues)),
        issues: issues,
        selected: selected,
        onChanged: onChanged,
        onAddWatch: onAddWatch,
        carded: carded,
      ),
    ),
  );
}

/// Opens the tag list to pick tags for a new card on [repository]; the
/// bottom Add button creates it through [onAdd].
void openAddByTags(
  BuildContext context, {
  required String repository,
  required List<GitHubIssue> issues,
  required AddTagWatch onAdd,
}) {
  Navigator.of(context).push<void>(
    MaterialPageRoute(
      builder: (_) => LabelFilterPage(
        repository: repository,
        options: Future.value(tagOptionsFor(issues)),
        issues: issues,
        selected: const {},
        onChanged: (_) {},
        onConfirm: onAdd,
      ),
    ),
  );
}

/// Labels found on [issues], most used first, then "No labels".
List<TagOption> tagOptionsFor(List<GitHubIssue> issues) {
  final counts = <String, int>{};
  final colors = <String, String>{};
  for (final issue in issues) {
    if (issue.labels.isEmpty) {
      counts.update('', (count) => count + 1, ifAbsent: () => 1);
    }
    for (final label in issue.labels) {
      counts.update(label, (count) => count + 1, ifAbsent: () => 1);
    }
    colors.addAll(issue.labelColors);
  }
  final names = counts.keys.where((label) => label.isNotEmpty).toList()
    ..sort((a, b) {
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
    this.onConfirm,
    this.carded = const {},
  });

  final String repository;
  final Future<List<TagOption>> options;
  final Set<String>? selected;
  final ValueChanged<Set<String>?> onChanged;

  /// Enables each row's + Card button (a new card for just that tag).
  final AddTagWatch? onAddWatch;

  /// Tags that already have a card of their own on this repo; their button
  /// shows ✓ Card instead.
  final Set<String> carded;

  /// Add mode: a bottom Add button creates a card from the checked tags.
  final AddTagWatch? onConfirm;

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
  /// (or creates the card in add mode) and closes the page.
  Future<void> _apply() async {
    final selected = _selected;
    final toast = toaster(context);
    Navigator.of(context).pop();
    final onConfirm = widget.onConfirm;
    if (onConfirm == null) {
      widget.onChanged(selected);
      return;
    }
    final error = await onConfirm(selected);
    if (error != null) toast(error);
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
        title: Text(widget.onConfirm == null ? 'Tags' : 'Add Card'),
        actions: [
          IconButton(
            key: const ValueKey('label-apply'),
            tooltip: widget.onConfirm == null ? 'Apply' : 'Add card',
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
                        : 'Unable to load tags.',
                    textAlign: TextAlign.center,
                  ),
                ),
              ),
              (null, _) => const Center(child: CircularProgressIndicator()),
              (final options?, _) => ListTileTheme(
                // Checkbox close to its tag.
                horizontalTitleGap: 4,
                child: ListView.builder(
                  itemCount: options.length,
                  itemBuilder: (context, index) => _tile(
                    options[index],
                    selected?.contains(options[index].name) ?? true,
                    scheme,
                  ),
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
      title: Row(
        children: [
          Container(
            width: 10,
            height: 10,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: label.isEmpty
                  ? Colors.transparent
                  : _hexColor(option.color),
              border: label.isEmpty
                  ? Border.all(color: scheme.onSurfaceVariant)
                  : null,
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              label.isEmpty ? 'No labels' : label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 14,
                fontStyle: label.isEmpty ? FontStyle.italic : FontStyle.normal,
              ),
            ),
          ),
        ],
      ),
      secondary: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (option.count case final count?)
            Text('$count', style: TextStyle(color: scheme.onSurfaceVariant)),
          if (widget.onAddWatch != null) ...[
            const SizedBox(width: 4),
            _CardButton(
              key: ValueKey('add-card-$label'),
              added: _carded.contains(label),
              onPressed: () => _addCard(label),
            ),
          ],
        ],
      ),
    );
  }
}

/// "+Card" on a tag row; "✓Card", filled, once that tag has a card.
/// Still pressable then: the same repo and tag may get another card.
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

Color _hexColor(String? hex) =>
    Color(int.tryParse('ff${hex ?? '8b949e'}', radix: 16) ?? 0xff8b949e);
