import 'dart:convert';
import 'dart:math';

import 'package:path/path.dart' as path;
import 'package:sqflite/sqflite.dart';

import '../models/note_change.dart';
import '../models/quiz_attempt.dart';
import '../models/study_note.dart';

class StudyStore {
  StudyStore() : _databaseName = _legacyDatabaseName;

  // Keep each user's notes and progress in a separate database.
  StudyStore.forAccount({required String projectId, required String userId})
    : _databaseName = _accountDatabaseName(projectId, userId);

  static const _legacyDatabaseName = 'learn_web_development.db';

  final String _databaseName;
  late final Future<Database> _database = _open();
  final _random = Random.secure();

  Future<Database> _open() async => openDatabase(
    path.join(await getDatabasesPath(), _databaseName),
    version: 3,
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
      await _createOnlineNotesTables(db);
      await _createNotesSettings(db);
    },
    onUpgrade: (db, oldVersion, _) async {
      if (oldVersion < 2) await _createOnlineNotesTables(db);
      if (oldVersion < 3) await _createNotesSettings(db);
    },
  );

  static String _accountDatabaseName(String projectId, String userId) {
    if (!RegExp(r'^[a-z][a-z0-9-]{0,29}$').hasMatch(projectId) ||
        userId.isEmpty) {
      throw StateError('The account storage identity is invalid.');
    }
    // Lowercase Base32 keeps UIDs distinct on case-insensitive filesystems.
    const alphabet = 'abcdefghijklmnopqrstuvwxyz234567';
    final encoded = StringBuffer();
    var bits = 0;
    var remaining = 0;
    for (final byte in utf8.encode(userId)) {
      bits = (bits << 8) | byte;
      remaining += 8;
      while (remaining >= 5) {
        remaining -= 5;
        encoded.write(alphabet[(bits >> remaining) & 31]);
      }
      bits &= (1 << remaining) - 1;
    }
    if (remaining > 0) encoded.write(alphabet[bits << (5 - remaining)]);
    return 'study_${projectId}_$encoded.db';
  }

  Future<void> _createNotesSettings(Database db) => db.execute('''
    CREATE TABLE note_settings (
      key TEXT PRIMARY KEY,
      value TEXT NOT NULL
    )
  ''');

  Future<String?> noteSetting(String key) async {
    final db = await _database;
    final rows = await db.query(
      'note_settings',
      columns: ['value'],
      where: 'key = ?',
      whereArgs: [key],
      limit: 1,
    );
    return rows.isEmpty ? null : rows.single['value'] as String;
  }

  Future<void> saveNoteSetting(String key, String value) async {
    final db = await _database;
    await db.insert('note_settings', {
      'key': key,
      'value': value,
    }, conflictAlgorithm: ConflictAlgorithm.replace);
  }

  Future<void> selectNotesSource(String source) async {
    if (_databaseName != _legacyDatabaseName) return;
    final db = await _database;
    await db.transaction((txn) async {
      final rows = await txn.query(
        'note_settings',
        where: 'key = ?',
        whereArgs: ['source'],
      );
      final previous = rows.isEmpty ? 'local-rest' : rows.single['value'];
      if (previous == source) return;

      // Preserve notes from an old backend as copies in the legacy store.
      await txn.rawInsert(
        '''
        INSERT INTO notes (topic_id, title, body, updated_at)
        SELECT topic_id, title, body, ? FROM online_notes
        ''',
        [_timestamp],
      );
      await txn.delete('online_notes');
      await txn.delete('note_changes');
      await txn.insert('note_settings', {
        'key': 'source',
        'value': source,
      }, conflictAlgorithm: ConflictAlgorithm.replace);
    });
  }

  Future<void> _createOnlineNotesTables(Database db) async {
    await db.execute('''
      CREATE TABLE online_notes (
        id INTEGER PRIMARY KEY,
        topic_id TEXT NOT NULL,
        title TEXT NOT NULL,
        body TEXT NOT NULL,
        version INTEGER NOT NULL
      )
    ''');
    await db.execute('''
      CREATE TABLE note_changes (
        sequence INTEGER PRIMARY KEY AUTOINCREMENT,
        operation_key TEXT NOT NULL UNIQUE,
        operation TEXT NOT NULL,
        id INTEGER NOT NULL,
        topic_id TEXT NOT NULL,
        title TEXT NOT NULL,
        body TEXT NOT NULL,
        version INTEGER NOT NULL,
        expected_version INTEGER
      )
    ''');
  }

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

  Future<List<StudyNote>> onlineNotes() async {
    final db = await _database;
    final rows = await db.query(
      'online_notes',
      orderBy: 'title COLLATE NOCASE, id',
    );
    return rows.map(StudyNote.fromRow).toList();
  }

  Future<List<NoteChange>> pendingNoteChanges() async {
    final db = await _database;
    final rows = await db.query('note_changes', orderBy: 'sequence');
    return rows.map(NoteChange.fromRow).toList();
  }

  Future<int> pendingNoteCount() async {
    final db = await _database;
    return Sqflite.firstIntValue(
      await db.rawQuery('SELECT COUNT(*) FROM note_changes'),
    )!;
  }

  // Save the note and its pending change in one transaction.
  Future<void> queueOnlineNote({
    int? id,
    required String topicId,
    required String title,
    required String body,
  }) async {
    final db = await _database;
    await db.transaction((txn) async {
      final current = id == null ? null : await _cachedOnlineNote(txn, id);
      final note = StudyNote(
        id: id ?? _newNoteId(),
        topicId: topicId,
        title: title,
        body: body,
        version: current == null ? 1 : current.version + 1,
      );
      if (current == null) {
        await txn.insert('online_notes', note.toRow());
      } else {
        await txn.update(
          'online_notes',
          note.toRow(),
          where: 'id = ?',
          whereArgs: [id],
        );
      }
      final operation = current == null
          ? NoteOperation.create
          : NoteOperation.update;
      await _queueNoteChange(
        txn,
        note,
        operation,
        expectedVersion: current?.version,
      );
    });
  }

  Future<void> queueOnlineDelete(int id) async {
    final db = await _database;
    await db.transaction((txn) async {
      final note = await _cachedOnlineNote(txn, id);
      await txn.delete('online_notes', where: 'id = ?', whereArgs: [id]);
      await _queueNoteChange(
        txn,
        note,
        NoteOperation.delete,
        expectedVersion: note.version,
      );
    });
  }

  Future<StudyNote> _cachedOnlineNote(DatabaseExecutor db, int id) async {
    final rows = await db.query(
      'online_notes',
      where: 'id = ?',
      whereArgs: [id],
    );
    if (rows.isEmpty) throw StateError('This note no longer exists.');
    return StudyNote.fromRow(rows.single);
  }

  // A stable, JavaScript-safe ID lets later offline edits refer to an unsent note.
  int _newNoteId() {
    const partSize = 1 << 26;
    final upperPart = _random.nextInt(partSize);
    final lowerPart = _random.nextInt(partSize);
    return upperPart * partSize + lowerPart + 1;
  }

  Future<void> _queueNoteChange(
    DatabaseExecutor db,
    StudyNote note,
    NoteOperation operation, {
    required int? expectedVersion,
  }) async {
    final key = [
      for (var i = 0; i < 16; i++)
        _random.nextInt(256).toRadixString(16).padLeft(2, '0'),
    ].join();
    await db.insert('note_changes', {
      ...note.toRow(),
      'operation': operation.name,
      'operation_key': key,
      'expected_version': expectedVersion,
    });
  }

  Future<void> acknowledgeNoteChange(int sequence) async {
    final db = await _database;
    await db.delete(
      'note_changes',
      where: 'sequence = ?',
      whereArgs: [sequence],
    );
  }

  // Keep the latest local draft if the server rejects the change.
  Future<void> keepConflictingNoteOnDevice(int id) async {
    final db = await _database;
    await db.transaction((txn) async {
      final rows = await txn.query(
        'note_changes',
        where: 'id = ?',
        whereArgs: [id],
        orderBy: 'sequence DESC',
        limit: 1,
      );
      if (rows.isEmpty) return;
      final note = StudyNote.fromRow(rows.single);
      await txn.insert('notes', {
        'topic_id': note.topicId,
        'title': note.title,
        'body': note.body,
        'updated_at': _timestamp,
      });
      await txn.delete('note_changes', where: 'id = ?', whereArgs: [id]);
      await txn.delete('online_notes', where: 'id = ?', whereArgs: [id]);
    });
  }

  Future<void> replaceOnlineNotes(List<StudyNote> notes) async {
    final db = await _database;
    await db.transaction((txn) async {
      final pending = await txn.query('note_changes', limit: 1);
      // Don't overwrite edits that are still waiting to sync.
      if (pending.isNotEmpty) return;
      final batch = txn.batch();
      batch.delete('online_notes');
      for (final note in notes) {
        batch.insert('online_notes', note.toRow());
      }
      await batch.commit(noResult: true);
    });
  }
}
