import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../data/study_store.dart';
import '../models/quiz_attempt.dart';
import '../models/study_note.dart';
import '../models/topic.dart';

class StudyController extends ChangeNotifier {
  static const questionsPerTopic = 10;

  final _store = StudyStore();
  List<Topic> _topics = [];
  Set<String> _completed = {};
  List<QuizAttempt> _attempts = [];
  final Set<String> _passed = {};
  List<StudyNote> _notes = [];
  bool _disposed = false;

  bool loading = true;
  String? loadError;

  List<Topic> get topics => List.unmodifiable(_topics);
  List<StudyNote> get notes => List.unmodifiable(_notes);
  List<QuizAttempt> get attempts => List.unmodifiable(_attempts);
  int get passedCount => _topics.where((topic) => hasPassed(topic.id)).length;
  int get attemptedCount =>
      _topics.where((topic) => latestAttempt(topic.id) != null).length;

  bool isComplete(String topicId) => _completed.contains(topicId);
  bool hasPassed(String topicId) => _passed.contains(topicId);

  Topic? get currentTopic {
    for (final topic in _topics) {
      if (!hasPassed(topic.id)) return topic;
    }
    return null;
  }

  bool canOpenTopic(String topicId) {
    for (final topic in _topics) {
      if (topic.id == topicId) return true;
      if (!hasPassed(topic.id)) return false;
    }
    return false;
  }

  bool canTakeQuiz(String topicId) =>
      canOpenTopic(topicId) && isComplete(topicId);

  QuizAttempt? latestAttempt(String topicId) {
    for (final attempt in _attempts) {
      if (attempt.topicId == topicId && attempt.total == questionsPerTopic) {
        return attempt;
      }
    }
    return null;
  }

  Future<void> initialise() async {
    loading = true;
    loadError = null;
    _refresh();
    try {
      final raw = await rootBundle.loadString('assets/course.json');
      final data = jsonDecode(raw) as List<Object?>;
      _topics = data
          .map((item) => Topic.fromJson(item! as Map<String, Object?>))
          .toList();
      if (_topics.isEmpty) {
        throw const FormatException('The course has no topics.');
      }
      if (_topics.any((topic) => topic.questions.length != questionsPerTopic)) {
        throw const FormatException('Each topic must have ten questions.');
      }
      _completed = await _store.completions();
      _attempts = await _store.attempts();
      _passed
        ..clear()
        ..addAll(
          _attempts
              .where(
                (attempt) =>
                    attempt.total == questionsPerTopic && attempt.isPerfect,
              )
              .map((attempt) => attempt.topicId),
        );
      _notes = await _store.notes();
    } catch (error) {
      debugPrint('Could not open the learning library: $error');
      loadError = 'Could not open the learning library. Please try again.';
    } finally {
      loading = false;
      _refresh();
    }
  }

  Future<void> complete(Topic topic) async {
    if (!canOpenTopic(topic.id)) {
      throw StateError('Pass the earlier quizzes first.');
    }
    await _store.complete(topic.id);
    _completed.add(topic.id);
    _refresh();
  }

  Future<QuizAttempt> submit(Topic topic, List<int?> answers) async {
    if (!canTakeQuiz(topic.id)) throw StateError('This quiz is locked.');
    if (answers.length != topic.questions.length ||
        answers.any((answer) => answer == null)) {
      throw StateError('Answer all questions before submitting.');
    }
    var score = 0;
    for (var index = 0; index < answers.length; index++) {
      final question = topic.questions[index];
      final answer = answers[index]!;
      if (answer < 0 || answer >= question.options.length) {
        throw StateError('Choose a valid answer for every question.');
      }
      if (answer == question.answer) score++;
    }
    final attempt = QuizAttempt(
      topicId: topic.id,
      score: score,
      total: topic.questions.length,
    );
    await _store.saveAttempt(attempt);
    _attempts.insert(0, attempt);
    if (attempt.isPerfect) _passed.add(topic.id);
    _refresh();
    return attempt;
  }

  Future<void> saveNote({
    int? id,
    required String topicId,
    required String title,
    required String body,
  }) async {
    await _store.saveNote(id: id, topicId: topicId, title: title, body: body);
    _notes = await _store.notes();
    _refresh();
  }

  Future<void> deleteNote(int id) async {
    await _store.deleteNote(id);
    _notes = await _store.notes();
    _refresh();
  }

  void _refresh() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
