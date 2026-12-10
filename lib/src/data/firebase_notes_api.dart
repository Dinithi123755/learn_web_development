import 'dart:async';
import 'dart:convert';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:http/http.dart' as http;

import '../models/note_change.dart';
import '../models/study_note.dart';
import 'notes_api.dart';

class FirebaseNotesApi implements NotesSource {
  FirebaseNotesApi() : _client = http.Client();

  static const _projectId = String.fromEnvironment('FIREBASE_PROJECT_ID');
  static const _databaseUrl = String.fromEnvironment('FIREBASE_DATABASE_URL');
  static bool get enabled => _projectId.isNotEmpty;

  final http.Client _client;
  FirebaseAuth? _auth;

  @override
  String get storageKey => 'firebase:$_projectId:$_databaseUrl';

  Future<Uri> _notesUrl([int? id]) async {
    final base = Uri.tryParse(_databaseUrl);
    if (base == null || base.scheme != 'https' || base.host.isEmpty) {
      throw const NotesApiException(
        'Configure the Firebase database HTTPS address.',
      );
    }
    try {
      final auth = _auth ??= await _openAuth();
      final user =
          auth.currentUser ??
          await auth.authStateChanges().first.timeout(
            const Duration(seconds: 5),
          ) ??
          (await auth.signInAnonymously().timeout(const Duration(seconds: 5)))
              .user;
      final token = await user?.getIdToken().timeout(
        const Duration(seconds: 5),
      );
      if (user == null || token == null) {
        throw const NotesApiException('Could not sign in to Firebase.');
      }
      final path = id == null
          ? '/users/${user.uid}/notes.json'
          : '/users/${user.uid}/notes/$id.json';
      return base.replace(path: path, queryParameters: {'auth': token});
    } on FirebaseException catch (error) {
      final message = error.code == 'operation-not-allowed'
          ? 'Enable Anonymous sign-in in Firebase Authentication.'
          : 'Could not sign in to Firebase (${error.code}).';
      throw NotesApiException(message);
    } on TimeoutException {
      throw const NotesApiException('Firebase sign-in timed out.');
    }
  }

  Future<FirebaseAuth> _openAuth() async {
    final app = await Firebase.initializeApp(
      options: const FirebaseOptions(
        apiKey: String.fromEnvironment('FIREBASE_API_KEY'),
        appId: String.fromEnvironment('FIREBASE_APP_ID'),
        messagingSenderId: String.fromEnvironment(
          'FIREBASE_MESSAGING_SENDER_ID',
        ),
        projectId: _projectId,
        databaseURL: _databaseUrl,
      ),
    );
    return FirebaseAuth.instanceFor(app: app);
  }

  @override
  Future<List<StudyNote>> fetchNotes() async {
    final response = await _send(http.Request('GET', await _notesUrl()));
    final data = _decode(response);
    if (data == null) return [];
    if (data is Map<String, Object?>) {
      return [for (final note in data.values) _parseNote(note)];
    }
    throw const NotesApiException('Firebase returned an invalid notes list.');
  }

  @override
  Future<void> sendChange(NoteChange change) async {
    final url = await _notesUrl(change.note.id);
    for (var attempts = 0; attempts < 3; attempts++) {
      final read = http.Request('GET', url)
        ..headers['X-Firebase-ETag'] = 'true';
      final snapshot = await _send(read);
      final data = _decode(snapshot);
      if (data case {'lastOperation': final String key}
          when key == change.key) {
        return;
      }
      if (data == null && change.operation == NoteOperation.delete) return;
      final current = data == null ? null : _parseNote(data);
      if (current?.version != change.expectedVersion) {
        throw const NotesApiException(
          'This note changed in Firebase.',
          rejected: true,
        );
      }
      final etag = snapshot.headers['etag'];
      if (etag == null) {
        throw const NotesApiException(
          'Firebase did not supply a note version.',
        );
      }
      final deleting = change.operation == NoteOperation.delete;
      final write = http.Request(deleting ? 'DELETE' : 'PUT', url)
        ..headers['If-Match'] = etag;
      if (!deleting) {
        write.headers['Content-Type'] = 'application/json; charset=utf-8';
        write.body = jsonEncode({
          ...change.note.toJson(),
          'version': change.note.version,
          'lastOperation': change.key,
        });
      }
      final result = await _send(write, allowConflict: true);
      if (result.statusCode == 200) return;
    }
    throw const NotesApiException(
      'Firebase was updated during sync. Retrying shortly.',
    );
  }

  Future<http.Response> _send(
    http.Request request, {
    bool allowConflict = false,
  }) async {
    final http.Response response;
    try {
      response = await _client
          .send(request)
          .then(http.Response.fromStream)
          .timeout(const Duration(seconds: 5));
    } on TimeoutException {
      throw const NotesApiException('Firebase took too long to respond.');
    } on http.ClientException {
      throw const NotesApiException('Could not reach Firebase.');
    }
    if (response.statusCode == 200 ||
        (allowConflict && response.statusCode == 412)) {
      return response;
    }
    if (response.statusCode == 401 || response.statusCode == 403) {
      throw const NotesApiException(
        'Firebase denied access. Check the database rules and sign-in.',
      );
    }
    throw NotesApiException('Firebase returned HTTP ${response.statusCode}.');
  }

  Object? _decode(http.Response response) {
    try {
      return jsonDecode(utf8.decode(response.bodyBytes));
    } on FormatException {
      throw const NotesApiException('Firebase sent an invalid response.');
    }
  }

  StudyNote _parseNote(Object? value) {
    if (value is Map<String, Object?>) {
      try {
        return StudyNote.fromJson(value);
      } on FormatException {
        throw const NotesApiException('Firebase sent an invalid note.');
      }
    }
    throw const NotesApiException('Firebase sent an invalid note.');
  }

  @override
  void close() => _client.close();
}
