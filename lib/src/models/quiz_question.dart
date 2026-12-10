class QuizQuestion {
  const QuizQuestion({
    required this.prompt,
    required this.options,
    required this.answer,
    required this.explanation,
  });

  final String prompt;
  final List<String> options;
  final int answer;
  final String explanation;

  factory QuizQuestion.fromJson(Map<String, Object?> json) => QuizQuestion(
    prompt: json['prompt']! as String,
    options: (json['options']! as List<Object?>).cast<String>(),
    answer: json['answer']! as int,
    explanation: json['explanation']! as String,
  );
}
