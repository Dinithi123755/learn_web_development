part of 'study_shell.dart';

class _NotesScreen extends StatelessWidget {
  const _NotesScreen();

  Future<void> _edit(
    BuildContext context, {
    StudyNote? note,
    bool online = true,
  }) async {
    final study = context.read<StudyController>();
    final draft = await showDialog<_NoteDraft>(
      context: context,
      builder: (_) => _NoteDialog(topics: study.topics, note: note),
    );
    if (draft == null || !context.mounted) return;
    try {
      // Device-only notes skip the sync queue.
      final save = online ? study.saveOnlineNote : study.saveNote;
      await save(
        id: note?.id,
        topicId: draft.topicId,
        title: draft.title,
        body: draft.body,
      );
    } catch (_) {
      if (context.mounted) _showSaveError(context);
    }
  }

  Future<void> _delete(
    BuildContext context,
    StudyNote note, {
    required bool online,
  }) async {
    final study = context.read<StudyController>();
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Delete this note?'),
        content: Text(note.title),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirmed != true || !context.mounted) return;
    try {
      final delete = online ? study.deleteOnlineNote : study.deleteNote;
      await delete(note.id);
    } catch (_) {
      if (context.mounted) _showSaveError(context);
    }
  }

  @override
  Widget build(BuildContext context) {
    final study = context.watch<StudyController>();
    final titles = {for (final topic in study.topics) topic.id: topic.title};
    final onlineNotes = study.onlineNotes;
    final deviceNotes = study.notes;
    final isSyncing = study.onlineNotesLoading;
    final syncError = study.onlineNotesError;
    final syncNotice = study.onlineNotesNotice;
    final pendingCount = study.pendingOnlineChanges;
    return ListView(
      padding: const EdgeInsets.fromLTRB(18, 12, 18, 22),
      children: [
        const _Heading(
          'My Notes',
          'Create and edit notes offline. Pending changes sync when connected.',
        ),
        Row(
          children: [
            Expanded(
              child: Text(
                'Online notes',
                style: Theme.of(context).textTheme.titleMedium,
              ),
            ),
            IconButton(
              tooltip: 'Refresh online notes',
              onPressed: isSyncing ? null : study.refreshOnlineNotes,
              icon: const Icon(Icons.refresh),
            ),
          ],
        ),
        if (isSyncing)
          const LinearProgressIndicator()
        else if (syncError != null)
          Text(
            syncError,
            style: TextStyle(color: Theme.of(context).colorScheme.error),
          )
        else if (onlineNotes.isEmpty && pendingCount == 0)
          const Text('No online notes yet.'),
        if (pendingCount > 0) Text('Pending changes: $pendingCount'),
        if (syncNotice != null) Text(syncNotice),
        const SizedBox(height: 8),
        FilledButton.icon(
          onPressed: isSyncing ? null : () => _edit(context),
          icon: const Icon(Icons.add),
          label: const Text('Add note'),
        ),
        for (final note in onlineNotes)
          _NoteCard(
            note: note,
            topicTitle: titles[note.topicId] ?? note.topicId,
            actions: [
              TextButton(
                onPressed: isSyncing ? null : () => _edit(context, note: note),
                child: const Text('Edit'),
              ),
              TextButton(
                onPressed: isSyncing
                    ? null
                    : () => _delete(context, note, online: true),
                child: const Text('Delete'),
              ),
            ],
          ),
        if (deviceNotes.isNotEmpty) ...[
          const SizedBox(height: 20),
          Text(
            'On this device',
            style: Theme.of(context).textTheme.titleMedium,
          ),
        ],
        for (final note in deviceNotes)
          _NoteCard(
            note: note,
            topicTitle: titles[note.topicId] ?? note.topicId,
            actions: [
              TextButton(
                onPressed: () => _edit(context, note: note, online: false),
                child: const Text('Edit'),
              ),
              TextButton(
                onPressed: () => _delete(context, note, online: false),
                child: const Text('Delete'),
              ),
            ],
          ),
      ],
    );
  }
}

class _NoteCard extends StatelessWidget {
  const _NoteCard({
    required this.note,
    required this.topicTitle,
    this.actions = const [],
  });

  final StudyNote note;
  final String topicTitle;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) => Card(
    child: ExpansionTile(
      title: Text(note.title),
      subtitle: Text(topicTitle),
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 7),
          child: Align(
            alignment: Alignment.centerLeft,
            child: SelectableText(note.body),
          ),
        ),
        if (actions.isNotEmpty)
          OverflowBar(alignment: MainAxisAlignment.end, children: actions),
      ],
    ),
  );
}

class _NoteDraft {
  const _NoteDraft(this.topicId, this.title, this.body);
  final String topicId;
  final String title;
  final String body;
}

class _NoteDialog extends StatefulWidget {
  const _NoteDialog({required this.topics, this.note});
  final List<Topic> topics;
  final StudyNote? note;

  @override
  State<_NoteDialog> createState() => _NoteDialogState();
}

class _NoteDialogState extends State<_NoteDialog> {
  final _key = GlobalKey<FormState>();
  late final _title = TextEditingController(text: widget.note?.title);
  late final _body = TextEditingController(text: widget.note?.body);
  late String _topicId = widget.note?.topicId ?? widget.topics.first.id;

  @override
  void dispose() {
    _title.dispose();
    _body.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(widget.note == null ? 'New note' : 'Edit note'),
    scrollable: true,
    content: Form(
      key: _key,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          DropdownButtonFormField<String>(
            initialValue: _topicId,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'Topic'),
            items: [
              for (final topic in widget.topics)
                DropdownMenuItem(
                  value: topic.id,
                  child: Text(topic.title, overflow: TextOverflow.ellipsis),
                ),
            ],
            onChanged: (value) {
              if (value != null) setState(() => _topicId = value);
            },
          ),
          const SizedBox(height: 12),
          TextFormField(
            controller: _title,
            maxLength: 90,
            decoration: const InputDecoration(labelText: 'Title'),
            validator: (value) =>
                (value ?? '').trim().isEmpty ? 'Enter a title.' : null,
          ),
          TextFormField(
            controller: _body,
            minLines: 3,
            maxLines: 6,
            maxLength: 3000,
            decoration: const InputDecoration(labelText: 'Note'),
            validator: (value) =>
                (value ?? '').trim().isEmpty ? 'Enter a note.' : null,
          ),
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Cancel'),
      ),
      FilledButton(
        onPressed: () {
          if (_key.currentState!.validate()) {
            Navigator.pop(
              context,
              _NoteDraft(_topicId, _title.text.trim(), _body.text.trim()),
            );
          }
        },
        child: const Text('Save'),
      ),
    ],
  );
}
