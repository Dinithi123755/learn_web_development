part of 'study_shell.dart';

class _NotesScreen extends StatelessWidget {
  const _NotesScreen();

  Future<void> _edit(BuildContext context, [StudyNote? note]) async {
    final study = context.read<StudyController>();
    final draft = await showDialog<_NoteDraft>(
      context: context,
      builder: (_) => _NoteDialog(topics: study.topics, note: note),
    );
    if (draft == null || !context.mounted) return;
    try {
      await study.saveNote(
        id: note?.id,
        topicId: draft.topicId,
        title: draft.title,
        body: draft.body,
      );
    } catch (_) {
      if (context.mounted) _showSaveError(context);
    }
  }

  Future<void> _delete(BuildContext context, StudyNote note) async {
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
      await study.deleteNote(note.id);
    } catch (_) {
      if (context.mounted) _showSaveError(context);
    }
  }

  @override
  Widget build(BuildContext context) {
    final study = context.watch<StudyController>();
    final titles = {for (final topic in study.topics) topic.id: topic.title};
    return ListView(
      padding: const EdgeInsets.fromLTRB(18, 12, 18, 22),
      children: [
        const _Heading(
          'My Notes',
          'Save notes with a topic and review them offline.',
        ),
        FilledButton.icon(
          onPressed: () => _edit(context),
          icon: const Icon(Icons.add),
          label: const Text('Add note'),
        ),
        const SizedBox(height: 12),
        if (study.notes.isEmpty)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 26),
            child: Center(child: Text('Your saved notes will appear here.')),
          ),
        for (final note in study.notes)
          Card(
            child: ExpansionTile(
              title: Text(note.title),
              subtitle: Text(titles[note.topicId] ?? note.topicId),
              children: [
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 7,
                  ),
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: SelectableText(note.body),
                  ),
                ),
                OverflowBar(
                  alignment: MainAxisAlignment.end,
                  children: [
                    TextButton(
                      onPressed: () => _edit(context, note),
                      child: const Text('Edit'),
                    ),
                    TextButton(
                      onPressed: () => _delete(context, note),
                      child: const Text('Delete'),
                    ),
                  ],
                ),
              ],
            ),
          ),
      ],
    );
  }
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
