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
          'Track finished lessons and quiz scores separately.',
        ),
        Card(
          color: const Color(0xFFECE5FF),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${study.completedCount} / ${study.topics.length} topics completed',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: 7),
                LinearProgressIndicator(
                  value: study.completedCount / study.topics.length,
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
                study.isComplete(topic.id)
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
    if (attempt != null) return Text('${attempt.score}/${attempt.total}');
    return Text(study.isComplete(topic.id) ? 'Quiz ready' : 'Quiz locked');
  }
}
