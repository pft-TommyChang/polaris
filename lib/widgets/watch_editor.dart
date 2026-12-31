import 'package:flutter/material.dart';

import '../github_issues.dart';
import 'github_link.dart';
import 'label_filter_page.dart';

class WatchEditor extends StatefulWidget {
  const WatchEditor({
    super.key,
    required this.github,
    required this.editing,
    required this.onSave,
    this.defaultOwner,
  });

  final GitHubIssues github;
  final IssueWatch? editing;

  /// Prefilled as "owner/" in the repo search (e.g. example).
  final String? defaultOwner;
  final Future<String?> Function(IssueWatch) onSave;

  @override
  State<WatchEditor> createState() => _WatchEditorState();
}

class _WatchEditorState extends State<WatchEditor> {
  String? _repository;
  Set<String>? _labels;
  String? _saveError;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    final editing = widget.editing;
    if (editing != null) {
      _repository = editing.repository;
      _labels = editing.labels;
    }
  }

  Future<void> _chooseRepository() async {
    final repository = await showDialog<String>(
      context: context,
      builder: (context) => _ChoiceDialog(
        title: 'Choose repo',
        searchHint: 'Repo name or owner/repo',
        load: widget.github.repositories,
        initialText: switch (_repository?.split('/').first ??
            widget.defaultOwner) {
          null => '',
          final owner => '$owner/',
        },
      ),
    );
    if (!mounted || repository == null || repository == _repository) return;
    setState(() {
      _repository = repository;
      _labels = null;
      _saveError = null;
    });
  }

  void _chooseTags() {
    final repository = _repository!;
    Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => LabelFilterPage(
          repository: repository,
          options: widget.github
              .labels(repository)
              .then(
                (labels) => [
                  for (final label in labels)
                    (name: label.name, color: label.color, count: null),
                  (name: '', color: null, count: null),
                ],
              ),
          selected: _labels,
          onChanged: (labels) => setState(() {
            _labels = labels;
            _saveError = null;
          }),
          onOpenTag: (label) => openGitHubLink(
            context,
            widget.github,
            withLabelQuery(IssueWatch(repository).url, {label}),
          ),
        ),
      ),
    );
  }

  Future<void> _save() async {
    setState(() {
      _saving = true;
      _saveError = null;
    });
    final error = await widget.onSave(IssueWatch.tagged(_repository!, _labels));
    if (!mounted) return;
    setState(() {
      _saving = false;
      _saveError = error;
    });
    if (error == null) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final canFilter = !_saving && _repository != null;
    return PopScope(
      canPop: !_saving,
      child: Scaffold(
        appBar: AppBar(
          title: Text(widget.editing == null ? 'Add Watch' : 'Edit Watch'),
          actions: [
            Padding(
              padding: const EdgeInsets.only(right: 14),
              child: FilledButton(
                onPressed: canFilter ? _save : null,
                child: Text(_saving ? 'Saving…' : 'Save'),
              ),
            ),
          ],
        ),
        body: ListView(
          padding: const EdgeInsets.fromLTRB(12, 4, 12, 12),
          children: [
            _ChoiceTile(
              icon: Icons.folder_outlined,
              label: 'Repo',
              value: _repository ?? 'Not selected',
              onTap: _saving ? null : _chooseRepository,
            ),
            const Divider(height: 1),
            _ChoiceTile(
              icon: Icons.sell_outlined,
              label: 'Labels',
              value: IssueWatch.tagged(_repository ?? '', _labels).labelsLabel,
              onTap: canFilter ? _chooseTags : null,
            ),
            if (_saveError case final message?)
              ListTile(
                leading: const Icon(Icons.error_outline),
                title: Text(message),
              ),
          ],
        ),
      ),
    );
  }
}

class _ChoiceTile extends StatelessWidget {
  const _ChoiceTile({
    required this.icon,
    required this.label,
    required this.value,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final String value;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => ListTile(
    leading: Icon(icon),
    title: Text(label),
    subtitle: Text(value),
    trailing: const Icon(Icons.chevron_right),
    enabled: onTap != null,
    onTap: onTap,
  );
}

class _ChoiceDialog extends StatefulWidget {
  const _ChoiceDialog({
    required this.title,
    required this.searchHint,
    required this.load,
    this.initialText = '',
  });

  final String title;
  final String searchHint;
  final Future<List<String>> Function(String) load;

  /// Prefilled search text, cursor at the end (e.g. "example/").
  final String initialText;

  @override
  State<_ChoiceDialog> createState() => _ChoiceDialogState();
}

class _ChoiceDialogState extends State<_ChoiceDialog> {
  late final _search = TextEditingController(text: widget.initialText);
  late Future<List<String>> _results = widget.load('');

  void _submit(String search) => setState(() => _results = widget.load(search));

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Dialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
      child: SizedBox(
        width: 450,
        height: 350,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      widget.title,
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.close),
                    tooltip: 'Clear selection',
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                ],
              ),
              TextField(
                controller: _search,
                autofocus: true,
                decoration: InputDecoration(
                  isDense: true,
                  labelText: widget.searchHint,
                  border: const OutlineInputBorder(),
                  suffixIcon: IconButton(
                    icon: const Icon(Icons.search),
                    tooltip: 'Search GitHub',
                    onPressed: () => _submit(_search.text),
                  ),
                ),
                onSubmitted: _submit,
              ),
              const SizedBox(height: 4),
              Expanded(
                child: FutureBuilder<List<String>>(
                  future: _results,
                  builder: (context, snapshot) {
                    if (snapshot.connectionState == ConnectionState.waiting) {
                      return const Center(child: CircularProgressIndicator());
                    }
                    return _choices(
                      snapshot.data ?? const <String>[],
                      error: snapshot.error,
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _choices(List<String> options, {Object? error}) {
    if (options.isEmpty) {
      return Center(
        child: Text(
          error == null ? 'No matching options.' : _errorMessage(error),
        ),
      );
    }
    return ListView(
      children: [
        for (final option in options)
          ListTile(
            dense: true,
            title: Text(option),
            onTap: () => Navigator.of(context).pop(option),
          ),
      ],
    );
  }
}

String _errorMessage(Object error) =>
    error is GitHubFailure ? error.message : 'Unable to load GitHub data.';
