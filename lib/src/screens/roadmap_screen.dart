part of 'study_shell.dart';

class _Roadmap extends StatelessWidget {
  const _Roadmap({required this.onOpen});
  final ValueChanged<Topic> onOpen;

  @override
  Widget build(BuildContext context) {
    final study = context.watch<StudyController>();
    final topics = study.topics;
    final next = study.currentTopic;
    final completedCount = study.quizCompletedCount;
    return ListView(
      padding: const EdgeInsets.fromLTRB(18, 12, 18, 22),
      children: [
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'Your learning roadmap',
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                const SizedBox(height: 12),
                Text('$completedCount of ${topics.length} quizzes completed'),
                const SizedBox(height: 8),
                LinearProgressIndicator(value: completedCount / topics.length),
                const SizedBox(height: 16),
                FilledButton(
                  onPressed: () => onOpen(next ?? topics.first),
                  child: Text(
                    next == null ? 'Revisit topics' : 'Continue learning',
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 16),
        const _Heading(
          'All topics',
          'Complete each quiz to unlock the next lesson.',
        ),
        for (var i = 0; i < topics.length; i++)
          _TopicProgressTile(
            topic: topics[i],
            number: i + 1,
            completed: study.hasCompletedQuiz(topics[i].id),
            onTap: study.canOpenTopic(topics[i].id)
                ? () => onOpen(topics[i])
                : null,
          ),
      ],
    );
  }
}

class _TopicProgressTile extends StatelessWidget {
  const _TopicProgressTile({
    required this.topic,
    required this.number,
    required this.completed,
    required this.onTap,
  });

  final Topic topic;
  final int number;
  final bool completed;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => Card(
    child: ListTile(
      onTap: onTap,
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
      leading: CircleAvatar(
        backgroundColor: completed ? _mint : const Color(0xFFECE5FF),
        foregroundColor: completed ? const Color(0xFF0C5943) : _violet,
        child: completed ? const Icon(Icons.check) : Text('$number'),
      ),
      title: Text(
        topic.title,
        style: const TextStyle(fontWeight: FontWeight.w700),
      ),
      subtitle: Text(
        onTap == null ? 'Complete the previous quiz' : topic.summary,
      ),
      trailing: Icon(onTap == null ? Icons.lock_outline : Icons.chevron_right),
    ),
  );
}
