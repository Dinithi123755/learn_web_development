import 'package:path/path.dart' as path;
import 'package:sqflite/sqflite.dart';

import '../models/quiz_attempt.dart';
import '../models/study_note.dart';

class StudyStore {
  late final Future<Database> _database = _open();

  Future<Database> _open() async => openDatabase(
    path.join(await getDatabasesPath(), 'learn_web_development.db'),
    version: 1,
    onCreate: (db, version) async {
      await db.execute('''
        CREATE TABLE completions (
          topic_id TEXT NOT NULL PRIMARY KEY,
          completed_at TEXT NOT NULL
        )
      ''');
      await db.execute('''
        CREATE TABLE quiz_attempts (
          id INTEGER PRIMARY KEY AUTOINCREMENT,
          topic_id TEXT NOT NULL,
          score INTEGER NOT NULL,
          total INTEGER NOT NULL,
          attempted_at TEXT NOT NULL
        )
      ''');
      await db.execute('''
        CREATE TABLE notes (
          id INTEGER PRIMARY KEY AUTOINCREMENT,
          topic_id TEXT NOT NULL,
          title TEXT NOT NULL,
          body TEXT NOT NULL,
          updated_at TEXT NOT NULL
        )
      ''');
    },
  );

  String get _timestamp => DateTime.now().toUtc().toIso8601String();

  Future<Set<String>> completions() async {
    final db = await _database;
    final rows = await db.query('completions', columns: ['topic_id']);
    return rows.map((row) => row['topic_id']! as String).toSet();
  }

  Future<void> complete(String topicId) async {
    final db = await _database;
    await db.insert('completions', {
      'topic_id': topicId,
      'completed_at': _timestamp,
    }, conflictAlgorithm: ConflictAlgorithm.ignore);
  }

  Future<List<QuizAttempt>> attempts() async {
    final db = await _database;
    final rows = await db.query('quiz_attempts', orderBy: 'id DESC');
    return rows.map(QuizAttempt.fromRow).toList();
  }

  Future<void> saveAttempt(QuizAttempt attempt) async {
    final db = await _database;
    await db.insert('quiz_attempts', {
      'topic_id': attempt.topicId,
      'score': attempt.score,
      'total': attempt.total,
      'attempted_at': _timestamp,
    });
  }

  Future<List<StudyNote>> notes() async {
    final db = await _database;
    final rows = await db.query('notes', orderBy: 'updated_at DESC, id DESC');
    return rows.map(StudyNote.fromRow).toList();
  }

  Future<void> saveNote({
    int? id,
    required String topicId,
    required String title,
    required String body,
  }) async {
    final db = await _database;
    final fields = {
      'topic_id': topicId,
      'title': title,
      'body': body,
      'updated_at': _timestamp,
    };
    if (id == null) {
      await db.insert('notes', fields);
      return;
    }
    await db.update('notes', fields, where: 'id = ?', whereArgs: [id]);
  }

  Future<void> deleteNote(int id) async {
    final db = await _database;
    await db.delete('notes', where: 'id = ?', whereArgs: [id]);
  }
}
