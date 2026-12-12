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
        Container(
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(24),
            gradient: const LinearGradient(
              colors: [Color(0xFF21114D), Color(0xFF5B35D6)],
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'YOUR LEARNING ROADMAP',
                style: TextStyle(
                  color: _mint,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 1.1,
                  fontSize: 11,
                ),
              ),
              const SizedBox(height: 8),
              const Text(
                'From first webpage\nto full-stack project',
                style: TextStyle(
                  color: Colors.white,
                  height: 1.12,
                  fontWeight: FontWeight.w800,
                  fontSize: 27,
                ),
              ),
              const SizedBox(height: 14),
              Text(
                '$completedCount of ${topics.length} quizzes completed',
                style: const TextStyle(color: Colors.white),
              ),
              const SizedBox(height: 7),
              LinearProgressIndicator(
                value: completedCount / topics.length,
                color: _mint,
                backgroundColor: Colors.white24,
                borderRadius: BorderRadius.circular(20),
              ),
              const SizedBox(height: 15),
              FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: _mint,
                  foregroundColor: _ink,
                ),
                onPressed: () => onOpen(next ?? topics.first),
                child: Text(
                  next == null ? 'Revisit topics' : 'Continue learning',
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 22),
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
