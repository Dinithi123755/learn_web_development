part of 'study_shell.dart';

class _ProgressScreen extends StatelessWidget {
  const _ProgressScreen();

  @override
  Widget build(BuildContext context) {
    final study = context.watch<StudyController>();
    return ListView(
      padding: const EdgeInsets.fromLTRB(18, 12, 18, 22),
      children: [
        const _Heading(
          'My Progress',
          'Track your lessons and completed quizzes.',
        ),
        Card(
          color: const Color(0xFFECE5FF),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${study.quizCompletedCount} / ${study.topics.length} quizzes completed',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: 7),
                LinearProgressIndicator(
                  value: study.quizCompletedCount / study.topics.length,
                ),
                const SizedBox(height: 12),
                Text('${study.attemptedCount} topic quizzes attempted'),
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),
        for (final topic in study.topics)
          Card(
            child: ListTile(
              title: Text(topic.title),
              subtitle: Text(
                !study.canOpenTopic(topic.id)
                    ? 'Topic locked'
                    : study.isComplete(topic.id)
                    ? 'Lesson completed'
                    : 'Lesson not completed',
              ),
              trailing: _quizStatus(study, topic),
            ),
          ),
      ],
    );
  }

  Widget _quizStatus(StudyController study, Topic topic) {
    final attempt = study.latestAttempt(topic.id);
    if (attempt != null) {
      return Text('Completed · ${attempt.score}/${attempt.total}');
    }
    return Text(study.canTakeQuiz(topic.id) ? 'Quiz ready' : 'Quiz locked');
  }
}
