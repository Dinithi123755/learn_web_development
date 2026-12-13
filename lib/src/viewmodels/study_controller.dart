import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../data/firebase_app_config.dart';
import '../data/firebase_rest_notes_api.dart';
import '../data/notes_api.dart';
import '../data/study_store.dart';
import '../models/quiz_attempt.dart';
import '../models/study_note.dart';
import '../models/topic.dart';

class StudyController extends ChangeNotifier {
  StudyController({NotesSource? notesApi, String? userId})
    : _notesApi = notesApi ?? _createNotesSource(userId),
      _store = userId == null
          ? StudyStore()
          : StudyStore.forAccount(
              projectId: FirebaseAppConfig.projectId,
              userId: userId,
            ) {
    final api = _notesApi;
    if (api is FirebaseRestNotesApi) {
      api.loadServerAddress = () => _store.noteSetting(_notesApiHostKey);
    }
  }

  static const questionsPerTopic = 10;
  static const _notesApiHostKey = 'notes_api_host';

  static NotesSource _createNotesSource(String? userId) {
    if (userId != null) return FirebaseRestNotesApi(userId: userId);
    if (FirebaseAppConfig.isConfigured) {
      throw StateError('An account is required for Firebase notes.');
    }
    return NotesApi();
  }

  final NotesSource _notesApi;
  final StudyStore _store;
  List<Topic> _topics = [];
  Set<String> _completed = {};
  List<QuizAttempt> _attempts = [];
  final Set<String> _quizCompleted = {};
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
  int get quizCompletedCount =>
      _topics.where((topic) => hasCompletedQuiz(topic.id)).length;
  int get attemptedCount =>
      _topics.where((topic) => latestAttempt(topic.id) != null).length;

  bool isComplete(String topicId) => _completed.contains(topicId);
  bool hasCompletedQuiz(String topicId) => _quizCompleted.contains(topicId);

  // Continue from the first topic with an unfinished quiz.
  Topic? get currentTopic {
    for (final topic in _topics) {
      if (!hasCompletedQuiz(topic.id)) return topic;
    }
    return null;
  }

  bool canOpenTopic(String topicId) {
    for (final topic in _topics) {
      if (topic.id == topicId) return true;
      if (!hasCompletedQuiz(topic.id)) return false;
    }
    return false;
  }

  // Finish the lesson to unlock its quiz.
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
    if (_disposed) return;
    loading = true;
    loadError = null;
    _refresh();
    try {
      // Load the course from the app so it works offline.
      final raw = await rootBundle.loadString('assets/course.json');
      if (_disposed) return;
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
      if (_disposed) return;
      _attempts = await _store.attempts();
      if (_disposed) return;
      _quizCompleted.clear();
      for (final attempt in _attempts) {
        if (attempt.total == questionsPerTopic) {
          _quizCompleted.add(attempt.topicId);
        }
      }
      await _store.selectNotesSource(_notesApi.storageKey);
      if (_disposed) return;
      _notes = await _store.notes();
      await _loadOnlineNotes();
    } catch (error) {
      debugPrint('Could not open the learning library: $error');
      loadError = error is StateError
          ? error.message.toString()
          : 'Could not open the learning library. Please try again.';
    } finally {
      loading = false;
      _refresh();
      if (loadError == null) _retryPendingNotes();
    }
  }

  Future<void> complete(Topic topic) async {
    if (!canOpenTopic(topic.id)) {
      throw StateError('Complete the earlier quizzes first.');
    }
    await _store.complete(topic.id);
    _completed.add(topic.id);
    _refresh();
  }

  Future<QuizAttempt> submit(Topic topic, List<int?> answers) async {
    if (!canTakeQuiz(topic.id)) throw StateError('This quiz is locked.');
    if (answers.length != topic.questions.length || answers.contains(null)) {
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
    // Submitting the quiz unlocks the next lesson at any score.
    _quizCompleted.add(topic.id);
    _refresh();
    return attempt;
  }

  Future<String> notesApiServerAddress() async {
    final savedHost = await _store.noteSetting(_notesApiHostKey);
    return savedHost ?? FirebaseRestNotesApi.defaultServerAddress;
  }

  Future<void> saveNotesApiServerAddress(String address) async {
    final host = address.trim();
    if (!FirebaseRestNotesApi.isValidServerAddress(host)) {
      throw const FormatException(
        'Enter a valid IP address or host name without the port.',
      );
    }
    await _store.saveNoteSetting(_notesApiHostKey, host);
    await refreshOnlineNotes();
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
    if (_disposed) return;
    _onlineNotes = await _store.onlineNotes();
    if (_disposed) return;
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
      // Show the saved change before waiting for the API.
      if (localChange != null) {
        await localChange();
        await _loadOnlineNotes();
        _refresh();
      }
      if (_disposed) return;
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
    // Retry only if there are changes left to sync.
    _notesRetry = Timer(
      const Duration(seconds: 8),
      () => unawaited(refreshOnlineNotes()),
    );
  }

  Future<void> _syncOnlineNotes() async {
    if (_disposed) return;
    final rejectedNoteIds = <int>{};
    // Send changes in order so a new note arrives before its edits.
    for (final change in await _store.pendingNoteChanges()) {
      if (_disposed) return;
      if (rejectedNoteIds.contains(change.note.id)) continue;
      try {
        await _notesApi.sendChange(change);
      } on NotesApiException catch (error) {
        if (_disposed) return;
        if (!error.rejected) rethrow;
        await _store.keepConflictingNoteOnDevice(change.note.id);
        if (_disposed) return;
        _notes = await _store.notes();
        rejectedNoteIds.add(change.note.id);
        _onlineNotesNotice =
            '${error.message} A copy was saved on this device.';
        continue;
      }
      if (_disposed) return;
      await _store.acknowledgeNoteChange(change.sequence);
    }
    if (_disposed) return;
    final notes = await _notesApi.fetchNotes();
    if (_disposed) return;
    await _store.replaceOnlineNotes(notes);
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
