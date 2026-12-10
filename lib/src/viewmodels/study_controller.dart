import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../data/firebase_notes_api.dart';
import '../data/notes_api.dart';
import '../data/study_store.dart';
import '../models/quiz_attempt.dart';
import '../models/study_note.dart';
import '../models/topic.dart';

class StudyController extends ChangeNotifier {
  StudyController({NotesSource? notesApi})
    : _notesApi =
          notesApi ??
          (FirebaseNotesApi.enabled ? FirebaseNotesApi() : NotesApi());

  static const questionsPerTopic = 10;

  final NotesSource _notesApi;
  final _store = StudyStore();
  List<Topic> _topics = [];
  Set<String> _completed = {};
  List<QuizAttempt> _attempts = [];
  final Set<String> _passed = {};
  List<StudyNote> _notes = [];
  List<StudyNote> _onlineNotes = [];
  bool _disposed = false;

  bool loading = true;
  String? loadError;
  bool _onlineNotesLoading = false;
  String? _onlineNotesError;
  String? _onlineNotesNotice;
  int _pendingOnlineChanges = 0;
  Timer? _notesRetry;

  List<Topic> get topics => List.unmodifiable(_topics);
  List<StudyNote> get notes => List.unmodifiable(_notes);
  List<StudyNote> get onlineNotes => List.unmodifiable(_onlineNotes);
  bool get onlineNotesLoading => _onlineNotesLoading;
  String? get onlineNotesError => _onlineNotesError;
  String? get onlineNotesNotice => _onlineNotesNotice;
  int get pendingOnlineChanges => _pendingOnlineChanges;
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
      await _store.selectNotesSource(_notesApi.storageKey);
      _notes = await _store.notes();
      await _loadOnlineNotes();
    } catch (error) {
      debugPrint('Could not open the learning library: $error');
      loadError = 'Could not open the learning library. Please try again.';
    } finally {
      loading = false;
      _refresh();
      if (loadError == null) _retryPendingNotes();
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

  Future<void> refreshOnlineNotes() => _updateOnlineNotes();

  Future<void> saveOnlineNote({
    int? id,
    required String topicId,
    required String title,
    required String body,
  }) => _updateOnlineNotes(
    () => _store.queueOnlineNote(
      id: id,
      topicId: topicId,
      title: title,
      body: body,
    ),
  );

  Future<void> deleteOnlineNote(int id) =>
      _updateOnlineNotes(() => _store.queueOnlineDelete(id));

  Future<void> _loadOnlineNotes() async {
    _onlineNotes = await _store.onlineNotes();
    _pendingOnlineChanges = await _store.pendingNoteCount();
  }

  Future<void> _updateOnlineNotes([
    Future<void> Function()? localChange,
  ]) async {
    if (_disposed || _onlineNotesLoading) {
      if (localChange != null) {
        throw StateError('Notes are already being synchronised.');
      }
      return;
    }
    _onlineNotesLoading = true;
    _notesRetry?.cancel();
    _onlineNotesError = null;
    _onlineNotesNotice = null;
    _refresh();
    try {
      if (localChange != null) {
        await localChange();
        await _loadOnlineNotes();
        _refresh();
      }
      try {
        await _syncOnlineNotes();
      } on NotesApiException catch (error) {
        _onlineNotesError = error.message;
      } catch (error) {
        debugPrint('Could not synchronise online notes: $error');
        _onlineNotesError = 'Could not synchronise notes. Try refreshing.';
      }
    } finally {
      try {
        await _loadOnlineNotes();
      } catch (error) {
        debugPrint('Could not read saved notes: $error');
        _onlineNotesError ??= 'Could not read saved notes.';
      } finally {
        _onlineNotesLoading = false;
        _refresh();
        _retryPendingNotes();
      }
    }
  }

  void _retryPendingNotes() {
    _notesRetry?.cancel();
    if (_disposed || _pendingOnlineChanges == 0) return;
    _notesRetry = Timer(
      const Duration(seconds: 8),
      () => unawaited(refreshOnlineNotes()),
    );
  }

  Future<void> _syncOnlineNotes() async {
    final rejectedNotes = <int>{};
    for (final change in await _store.pendingNoteChanges()) {
      if (rejectedNotes.contains(change.note.id)) continue;
      try {
        await _notesApi.sendChange(change);
      } on NotesApiException catch (error) {
        if (!error.rejected) rethrow;
        await _store.keepConflictingNoteOnDevice(change.note.id);
        _notes = await _store.notes();
        rejectedNotes.add(change.note.id);
        _onlineNotesNotice =
            '${error.message} A copy was saved on this device.';
        continue;
      }
      await _store.acknowledgeNoteChange(change.sequence);
    }
    await _store.replaceOnlineNotes(await _notesApi.fetchNotes());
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
    _notesRetry?.cancel();
    _notesApi.close();
    super.dispose();
  }
}
