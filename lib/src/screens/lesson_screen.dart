part of 'study_shell.dart';

class _LessonScreen extends StatefulWidget {
  const _LessonScreen({
    super.key,
    required this.topic,
    required this.nextTopic,
    required this.onOpen,
    required this.onQuizzes,
  });
  final Topic topic;
  final Topic? nextTopic;
  final ValueChanged<Topic> onOpen;
  final VoidCallback onQuizzes;

  @override
  State<_LessonScreen> createState() => _LessonScreenState();
}

class _LessonScreenState extends State<_LessonScreen> {
  bool _saving = false;

  Future<void> _complete() async {
    if (_saving) return;
    setState(() => _saving = true);
    try {
      await context.read<StudyController>().complete(widget.topic);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Topic completed. Your quiz is unlocked.'),
        ),
      );
    } catch (_) {
      if (mounted) _showSaveError(context);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final completed = context.watch<StudyController>().isComplete(
      widget.topic.id,
    );
    return ListView(
      padding: const EdgeInsets.fromLTRB(18, 12, 18, 24),
      children: [
        _Heading(widget.topic.title, widget.topic.summary),
        Text(
          widget.topic.theory,
          style: const TextStyle(fontSize: 16, height: 1.5),
        ),
        const SizedBox(height: 20),
        const Text(
          'Example',
          style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 8),
        Container(
          padding: const EdgeInsets.fromLTRB(14, 7, 10, 14),
          decoration: BoxDecoration(
            color: const Color(0xFF211A3D),
            borderRadius: BorderRadius.circular(15),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Align(
                alignment: Alignment.centerRight,
                child: IconButton(
                  tooltip: 'Copy example',
                  color: Colors.white,
                  icon: const Icon(Icons.copy_outlined, size: 19),
                  onPressed: () async {
                    await Clipboard.setData(
                      ClipboardData(text: widget.topic.example),
                    );
                    if (!context.mounted) return;
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(content: Text('Example copied.')),
                    );
                  },
                ),
              ),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: SelectableText(
                  widget.topic.example,
                  style: const TextStyle(
                    fontFamily: 'monospace',
                    color: Colors.white,
                    height: 1.5,
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        Text(widget.topic.outcome, style: const TextStyle(height: 1.5)),
        const SizedBox(height: 24),
        if (!completed)
          FilledButton.icon(
            onPressed: _saving ? null : _complete,
            icon: const Icon(Icons.check),
            label: Text(_saving ? 'Saving…' : 'Mark topic complete'),
          )
        else ...[
          const Text(
            'Topic completed. Quiz unlocked.',
            style: TextStyle(
              color: Color(0xFF0C5943),
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 10),
          if (widget.nextTopic case final Topic next)
            FilledButton(
              onPressed: () => widget.onOpen(next),
              child: const Text('Next topic'),
            ),
          OutlinedButton(
            onPressed: widget.onQuizzes,
            child: const Text('Go to quizzes'),
          ),
        ],
      ],
    );
  }
}
