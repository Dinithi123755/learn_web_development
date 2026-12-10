class QuizAttempt {
  const QuizAttempt({
    required this.topicId,
    required this.score,
    required this.total,
  });

  final String topicId;
  final int score;
  final int total;

  bool get isPerfect => total > 0 && score == total;

  factory QuizAttempt.fromRow(Map<String, Object?> row) => QuizAttempt(
    topicId: row['topic_id']! as String,
    score: row['score']! as int,
    total: row['total']! as int,
  );
}
