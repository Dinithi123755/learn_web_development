import 'quiz_question.dart';

class Topic {
  const Topic({
    required this.id,
    required this.title,
    required this.summary,
    required this.theory,
    required this.example,
    required this.outcome,
    required this.questions,
  });

  final String id;
  final String title;
  final String summary;
  final String theory;
  final String example;
  final String outcome;
  final List<QuizQuestion> questions;

  factory Topic.fromJson(Map<String, Object?> json) => Topic(
    id: json['id']! as String,
    title: json['title']! as String,
    summary: json['summary']! as String,
    theory: json['theory']! as String,
    example: json['example']! as String,
    outcome: json['outcome']! as String,
    questions: (json['questions']! as List<Object?>)
        .map((item) => QuizQuestion.fromJson(item! as Map<String, Object?>))
        .toList(),
  );
}
