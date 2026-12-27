import 'package:flutter/material.dart';

import '../github_issues.dart';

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
  });

  final String repository;
  final Future<List<TagOption>> options;
  final Set<String>? selected;
  final ValueChanged<Set<String>?> onChanged;

  /// Enables the right-click "new card" menu on each tag.
  final AddTagWatch? onAddWatch;

  /// Add mode: a bottom Add button creates a card from the checked tags.
  final AddTagWatch? onConfirm;

  /// When given, the page shows how many of these issues the tags keep.
  final List<GitHubIssue>? issues;

  @override
  State<LabelFilterPage> createState() => _LabelFilterPageState();
}

class _LabelFilterPageState extends State<LabelFilterPage> {
  late Set<String>? _selected = widget.selected;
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

  void _set(Set<String>? selected) {
    final next = selected == null || _all.every(selected.contains)
        ? null
        : selected;
    setState(() => _selected = next);
    widget.onChanged(next);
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
    final issues = widget.issues;

    return Scaffold(
      appBar: AppBar(
        title: Text(widget.onConfirm == null ? 'Tags' : 'Add Card'),
        actions: [
          TextButton(
            key: const ValueKey('label-select-all'),
            onPressed: options == null || selected == null
                ? null
                : () => _set(null),
            child: const Text('Select all'),
          ),
          TextButton(
            key: const ValueKey('label-clear'),
            onPressed: options == null || selected?.isEmpty == true
                ? null
                : () => _set({}),
            child: const Text('Clear'),
          ),
          const SizedBox(width: 8),
        ],
      ),
      bottomNavigationBar: switch (widget.onConfirm) {
        null => null,
        final onConfirm => SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
            child: FilledButton.icon(
              key: const ValueKey('add-card-confirm'),
              icon: const Icon(Icons.add),
              label: Text(
                'Add ${widget.repository.split('/').last} · '
                '${IssueWatch.tagged(widget.repository, selected).labelsLabel}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              // A card on no tags would always be empty.
              onPressed: options == null || selected?.isEmpty == true
                  ? null
                  : () async {
                      final messenger = ScaffoldMessenger.of(context);
                      Navigator.of(context).pop();
                      final error = await onConfirm(selected);
                      if (error != null) {
                        messenger.showSnackBar(SnackBar(content: Text(error)));
                      }
                    },
            ),
          ),
        ),
      },
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 10),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    widget.repository.split('/').last,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                ),
                const SizedBox(width: 12),
                Flexible(
                  flex: 2,
                  child: Text(
                    issues == null
                        ? (selected == null
                              ? 'All tags'
                              : '${selected.length} selected')
                        : 'Showing '
                              '${IssueSnapshot(issues).withLabels(selected).count}'
                              ' of ${issues.length} issues',
                    key: const ValueKey('label-filter-summary'),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: scheme.onSurfaceVariant),
                  ),
                ),
              ],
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
              (final options?, _) => ListView.builder(
                itemCount: options.length,
                itemBuilder: (context, index) => _tile(
                  options[index],
                  selected?.contains(options[index].name) ?? true,
                  scheme,
                ),
              ),
            },
          ),
        ],
      ),
    );
  }

  /// Right-click menu: start a new card on this repo for the clicked tag,
  /// or for every checked tag.
  Future<void> _showAddMenu(Offset position, String label) async {
    final onAddWatch = widget.onAddWatch;
    if (onAddWatch == null) return;
    final repoName = widget.repository.split('/').last;
    final checked = _selected;
    final overlay =
        Overlay.of(context).context.findRenderObject()! as RenderBox;
    final choice = await showMenu<Set<String>>(
      context: context,
      position: RelativeRect.fromRect(
        position & const Size(1, 1),
        Offset.zero & overlay.size,
      ),
      items: [
        PopupMenuItem(
          key: const ValueKey('add-tag-watch'),
          value: {label},
          child: ListTile(
            dense: true,
            leading: const Icon(Icons.add_card_outlined),
            title: Text(
              'New card: $repoName · ${label.isEmpty ? 'No labels' : label}',
            ),
          ),
        ),
        if (checked != null && checked.length > 1)
          PopupMenuItem(
            key: const ValueKey('add-checked-watch'),
            value: {...checked},
            child: ListTile(
              dense: true,
              leading: const Icon(Icons.library_add_outlined),
              title: Text(
                'New card: $repoName · ${checked.length} checked tags',
              ),
            ),
          ),
      ],
    );
    if (choice == null || !mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    final error = await onAddWatch(choice);
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(
            error ??
                'Added card: $repoName · '
                    '${IssueWatch.tagged(widget.repository, choice).labelsLabel}',
          ),
        ),
      );
  }

  Widget _tile(TagOption option, bool checked, ColorScheme scheme) {
    final label = option.name;
    return GestureDetector(
      onSecondaryTapUp: widget.onAddWatch == null
          ? null
          : (details) => _showAddMenu(details.globalPosition, label),
      child: _checkboxTile(option, checked, scheme),
    );
  }

  Widget _checkboxTile(TagOption option, bool checked, ColorScheme scheme) {
    final label = option.name;
    return CheckboxListTile(
      key: ValueKey('label-toggle-$label'),
      dense: true,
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
      secondary: option.count == null
          ? null
          : Text(
              '${option.count}',
              style: TextStyle(color: scheme.onSurfaceVariant),
            ),
    );
  }
}

Color _hexColor(String? hex) =>
    Color(int.tryParse('ff${hex ?? '8b949e'}', radix: 16) ?? 0xff8b949e);
