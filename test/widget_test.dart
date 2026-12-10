import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:learn_web_development/src/models/quiz_attempt.dart';
import 'package:learn_web_development/src/models/topic.dart';

void main() {
  late List<Topic> topics;

  setUpAll(() async {
    final jsonText = await File('assets/course.json').readAsString();
    final decoded = jsonDecode(jsonText);

    if (decoded is! List) {
      throw const FormatException('Course data must be a list.');
    }

    topics = decoded.map((item) {
      if (item is! Map) {
        throw const FormatException('Each topic must be an object.');
      }
      return Topic.fromJson(Map<String, Object?>.from(item));
    }).toList();
  });

  group('Course content', () {
    test('contains 26 learning topics', () {
      expect(topics, hasLength(26));
    });

    test('every topic has lesson content and 10 valid questions', () {
      for (final topic in topics) {
        expect(topic.title.trim(), isNotEmpty);
        expect(topic.theory.trim(), isNotEmpty);
        expect(topic.example.trim(), isNotEmpty);
        expect(topic.questions, hasLength(10));

        for (final question in topic.questions) {
          expect(question.prompt.trim(), isNotEmpty);
          expect(question.explanation.trim(), isNotEmpty);
          expect(question.options.length, greaterThan(1));
          expect(
            question.answer >= 0 && question.answer < question.options.length,
            isTrue,
            reason: 'Invalid answer index in "${topic.title}".',
          );
        }
      }
    });
  });

  group('Quiz attempts', () {
    test('reads a saved quiz result correctly', () {
      final attempt = QuizAttempt.fromRow({
        'topic_id': 'html',
        'score': 8,
        'total': 10,
      });

      expect(attempt.topicId, 'html');
      expect(attempt.score, 8);
      expect(attempt.total, 10);
      expect(attempt.isPerfect, isFalse);
    });

    test('recognises a perfect quiz result', () {
      final attempt = QuizAttempt(topicId: 'html', score: 10, total: 10);

      expect(attempt.isPerfect, isTrue);
    });
  });
}
