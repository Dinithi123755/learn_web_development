part of 'study_shell.dart';

class _QuizList extends StatelessWidget {
  const _QuizList({required this.onOpen});
  final ValueChanged<Topic> onOpen;

  @override
  Widget build(BuildContext context) {
    final study = context.watch<StudyController>();
    return ListView(
      padding: const EdgeInsets.fromLTRB(18, 12, 18, 22),
      children: [
        const _Heading(
          'Topic Quizzes',
          'Complete a lesson to unlock its quiz.',
        ),
        for (final topic in study.topics) _quizTile(study, topic),
      ],
    );
  }

  Widget _quizTile(StudyController study, Topic topic) {
    final unlocked = study.canTakeQuiz(topic.id);
    return Card(
      child: ListTile(
        leading: Icon(
          unlocked ? Icons.fact_check_outlined : Icons.lock_outline,
        ),
        title: Text(topic.title),
        subtitle: Text(_status(study, topic, unlocked)),
        trailing: unlocked ? const Icon(Icons.chevron_right) : null,
        onTap: unlocked ? () => onOpen(topic) : null,
      ),
    );
  }
}

String _status(StudyController study, Topic topic, bool unlocked) {
  if (!study.canOpenTopic(topic.id)) {
    return 'Locked · Complete the previous quiz';
  }
  if (!unlocked) return 'Locked · Finish the lesson';
  final attempt = study.latestAttempt(topic.id);
  if (attempt != null) {
    return 'Completed · Latest score: ${attempt.score}/${attempt.total}';
  }
  return 'Ready · ${topic.questions.length} questions';
}

class _QuizScreen extends StatefulWidget {
  const _QuizScreen({
    super.key,
    required this.topic,
    required this.nextTopic,
    required this.onOpenLesson,
    required this.onBack,
  });
  final Topic topic;
  final Topic? nextTopic;
  final ValueChanged<Topic> onOpenLesson;
  final VoidCallback onBack;

  @override
  State<_QuizScreen> createState() => _QuizScreenState();
}

class _QuizScreenState extends State<_QuizScreen> {
  late List<int?> _answers;
  QuizAttempt? _result;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _answers = List.filled(widget.topic.questions.length, null);
  }

  Future<void> _submit() async {
    if (_saving || _result != null) return;
    setState(() => _saving = true);
    try {
      final result = await context.read<StudyController>().submit(
        widget.topic,
        _answers,
      );
      if (mounted) setState(() => _result = result);
    } catch (_) {
      if (mounted) _showSaveError(context);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) => ListView(
    // Start at the top so the score is visible after submission.
    key: ValueKey(_result != null),
    padding: const EdgeInsets.fromLTRB(18, 12, 18, 22),
    children: [
      Align(
        alignment: Alignment.centerLeft,
        child: TextButton.icon(
          onPressed: widget.onBack,
          icon: const Icon(Icons.arrow_back),
          label: const Text('All quizzes'),
        ),
      ),
      _Heading(
        widget.topic.title,
        _result == null
            ? 'Answer all questions to unlock the next lesson.'
            : 'Review your answers and explanations.',
      ),
      if (_result case final QuizAttempt result) ..._feedback(result),
      for (var i = 0; i < widget.topic.questions.length; i++) _question(i),
      if (_result != null) ..._resultActions(),
      const SizedBox(height: 12),
      if (_result == null)
        FilledButton(
          onPressed: _saving || _answers.contains(null) ? null : _submit,
          child: Text(_saving ? 'Saving…' : 'Submit answers'),
        ),
    ],
  );

  List<Widget> _feedback(QuizAttempt result) {
    final next = widget.nextTopic;
    final perfect = result.isPerfect;
    return [
      Card(
        color: perfect ? _mint : const Color(0xFFFFF0D5),
        child: ListTile(
          leading: Icon(
            perfect ? Icons.check_circle_outline : Icons.school_outlined,
          ),
          title: Text('Score: ${result.score}/${result.total}'),
          subtitle: Text(
            next == null
                ? 'Roadmap complete. Review the correct answers below.'
                : 'Next lesson unlocked. Review the correct answers below.',
          ),
        ),
      ),
    ];
  }

  List<Widget> _resultActions() => [
    if (widget.nextTopic case final Topic next)
      FilledButton(
        onPressed: () => widget.onOpenLesson(next),
        child: const Text('Next lesson'),
      ),
    OutlinedButton(
      onPressed: () => setState(() {
        _answers = List.filled(widget.topic.questions.length, null);
        _result = null;
      }),
      child: const Text('Try quiz again'),
    ),
    const SizedBox(height: 12),
  ];

  Widget _question(int index) {
    final question = widget.topic.questions[index];
    final selectedAnswer = _answers[index];
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '${index + 1}. ${question.prompt}',
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 8),
            for (var option = 0; option < question.options.length; option++)
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: Icon(
                  _result != null && option == question.answer
                      ? Icons.check_circle_outline
                      : _answers[index] == option
                      ? Icons.radio_button_checked
                      : Icons.radio_button_off,
                ),
                title: Text(question.options[option]),
                selected: _answers[index] == option,
                onTap: _result != null || _saving
                    ? null
                    : () => setState(() => _answers[index] = option),
              ),
            if (_result != null && selectedAnswer != null) ...[
              const SizedBox(height: 6),
              Text(
                selectedAnswer == question.answer
                    ? 'Correct answer: ${question.options[question.answer]}'
                    : 'Your answer: ${question.options[selectedAnswer]}\n'
                          'Correct answer: ${question.options[question.answer]}',
                style: TextStyle(
                  color: selectedAnswer == question.answer
                      ? const Color(0xFF17594A)
                      : Theme.of(context).colorScheme.error,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
            if (_result != null)
              Text(
                question.explanation,
                style: const TextStyle(color: Color(0xFF17594A)),
              ),
          ],
        ),
      ),
    );
  }
}
