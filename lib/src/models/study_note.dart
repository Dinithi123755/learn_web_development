class StudyNote {
  const StudyNote({
    required this.id,
    required this.topicId,
    required this.title,
    required this.body,
  });

  final int id;
  final String topicId;
  final String title;
  final String body;

  factory StudyNote.fromRow(Map<String, Object?> row) => StudyNote(
    id: row['id']! as int,
    topicId: row['topic_id']! as String,
    title: row['title']! as String,
    body: row['body']! as String,
  );
}
