class StudyNote {
  const StudyNote({
    required this.id,
    required this.topicId,
    required this.title,
    required this.body,
    this.version = 1,
  });

  final int id;
  final String topicId;
  final String title;
  final String body;
  final int version;

  factory StudyNote.fromRow(Map<String, Object?> row) => StudyNote(
    id: row['id']! as int,
    topicId: row['topic_id']! as String,
    title: row['title']! as String,
    body: row['body']! as String,
    version: row['version'] as int? ?? 1,
  );

  factory StudyNote.fromJson(Map<String, Object?> json) {
    final id = json['id'];
    final topicId = json['topicId'];
    final title = json['title'];
    final body = json['body'];
    final version = json['version'] ?? 1;

    if (id is! int ||
        topicId is! String ||
        title is! String ||
        body is! String ||
        version is! int ||
        version <= 0) {
      throw const FormatException('Invalid note fields.');
    }

    return StudyNote(
      id: id,
      topicId: topicId,
      title: title,
      body: body,
      version: version,
    );
  }

  Map<String, Object?> toRow() => {
    'id': id,
    'topic_id': topicId,
    'title': title,
    'body': body,
    'version': version,
  };

  Map<String, Object> toJson() => {
    'id': id,
    'topicId': topicId,
    'title': title,
    'body': body,
  };
}
