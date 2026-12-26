import 'package:flutter/material.dart';

import '../github_issues.dart';

class WatchEditor extends StatefulWidget {
  const WatchEditor({
    super.key,
    required this.github,
    required this.editing,
    required this.onSave,
  });

  final GitHubIssues github;
  final IssueWatch? editing;
  final Future<String?> Function(IssueWatch) onSave;

  @override
  State<WatchEditor> createState() => _WatchEditorState();
}

class _WatchEditorState extends State<WatchEditor> {
  String? _repository;
  String? _assignee;
  String? _status;
  String? _saveError;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    final editing = widget.editing;
    if (editing != null) {
      _repository = editing.repository;
      _assignee = editing.assignee;
      _status = editing.status;
    }
  }

  Future<void> _chooseRepository() async {
    final repository = await showDialog<String>(
      context: context,
      builder: (context) => _ChoiceDialog(
        title: '選擇 repo',
        searchHint: 'Repo 名稱或 owner/repo',
        load: widget.github.repositories,
      ),
    );
    if (!mounted || repository == null || repository == _repository) return;
    setState(() {
      _repository = repository;
      _assignee = null;
      _status = null;
      _saveError = null;
    });
  }

  Future<void> _choose(
    String field,
    Future<List<String>> Function(String) load,
    ValueChanged<String?> select,
  ) async {
    final option = await showDialog<String>(
      context: context,
      builder: (context) => _ChoiceDialog(
        title: '選擇 $field',
        searchHint: '搜尋 $field',
        loadChoices: () => load(_repository!),
        allLabel: field == 'assignee' ? '全部 assignee' : '所有狀態',
        labelFor: field == 'status' ? (status) => status.statusLabel : null,
      ),
    );
    if (!mounted || option == null) return;
    setState(() {
      select(option.isEmpty ? null : option);
      _saveError = null;
    });
  }

  Future<void> _save() async {
    setState(() {
      _saving = true;
      _saveError = null;
    });
    final error = await widget.onSave(
      IssueWatch(_repository!, _assignee, _status),
    );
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
          title: Text(widget.editing == null ? '新增監控' : '修改監控'),
          actions: [
            Padding(
              padding: const EdgeInsets.only(right: 14),
              child: FilledButton(
                onPressed: canFilter ? _save : null,
                child: Text(_saving ? '儲存中…' : '儲存'),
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
              value: _repository ?? '尚未選擇',
              onTap: _saving ? null : _chooseRepository,
            ),
            const Divider(height: 1),
            _ChoiceTile(
              icon: Icons.person_outline,
              label: 'Assignee（選填）',
              value: _assignee ?? '全部 assignee',
              onTap: canFilter
                  ? () => _choose(
                      'assignee',
                      widget.github.assignees,
                      (value) => _assignee = value,
                    )
                  : null,
            ),
            const Divider(height: 1),
            _ChoiceTile(
              icon: Icons.flag_outlined,
              label: 'Status（選填）',
              value: _status?.statusLabel ?? '所有狀態',
              onTap: canFilter
                  ? () => _choose(
                      'status',
                      widget.github.openStatuses,
                      (value) => _status = value,
                    )
                  : null,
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
    this.loadChoices,
    this.load,
    this.allLabel,
    this.labelFor,
  });

  final String title;
  final String searchHint;
  final Future<List<String>> Function()? loadChoices;
  final String? allLabel;
  final String Function(String)? labelFor;
  final Future<List<String>> Function(String)? load;

  @override
  State<_ChoiceDialog> createState() => _ChoiceDialogState();
}

class _ChoiceDialogState extends State<_ChoiceDialog> {
  final _search = TextEditingController();
  late Future<List<String>>? _results =
      widget.load?.call('') ?? widget.loadChoices?.call();

  void _submit(String search) =>
      setState(() => _results = widget.load!(search));

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final remote = widget.load != null;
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
                    tooltip: '取消選擇',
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
                  suffixIcon: remote
                      ? IconButton(
                          icon: const Icon(Icons.search),
                          tooltip: '搜尋 GitHub',
                          onPressed: () => _submit(_search.text),
                        )
                      : const Icon(Icons.search),
                ),
                onSubmitted: remote ? _submit : null,
                onChanged: remote ? null : (_) => setState(() {}),
              ),
              const SizedBox(height: 4),
              Expanded(
                child: FutureBuilder<List<String>>(
                  future: _results,
                  builder: (context, snapshot) {
                    if (snapshot.connectionState == ConnectionState.waiting) {
                      return const Center(child: CircularProgressIndicator());
                    }
                    final term = _search.text.trim().toLowerCase();
                    final choices = snapshot.data ?? const <String>[];
                    return _choices(
                      remote
                          ? choices
                          : choices
                                .where(
                                  (choice) =>
                                      choice.toLowerCase().contains(term),
                                )
                                .toList(),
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
    final all = widget.allLabel;
    if (all == null && options.isEmpty) {
      return Center(
        child: Text(error == null ? '沒有符合條件的選項。' : _errorMessage(error)),
      );
    }
    return ListView(
      children: [
        if (all != null)
          ListTile(
            dense: true,
            title: Text(all),
            onTap: () => Navigator.of(context).pop(''),
          ),
        if (error != null)
          ListTile(title: Text(_errorMessage(error)))
        else
          for (final option in options)
            ListTile(
              dense: true,
              title: Text(widget.labelFor?.call(option) ?? option),
              onTap: () => Navigator.of(context).pop(option),
            ),
      ],
    );
  }
}

String _errorMessage(Object error) =>
    error is GitHubFailure ? error.message : '無法讀取 GitHub 資料。';
