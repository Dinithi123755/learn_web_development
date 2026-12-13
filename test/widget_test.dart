import 'dart:convert';
import 'dart:io';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:learn_web_development/src/data/firebase_auth_service.dart';
import 'package:learn_web_development/src/data/firebase_notes_api.dart';
import 'package:learn_web_development/src/models/note_change.dart';
import 'package:learn_web_development/src/models/quiz_attempt.dart';
import 'package:learn_web_development/src/models/study_note.dart';
import 'package:learn_web_development/src/models/topic.dart';
import 'package:learn_web_development/src/screens/login_screen.dart';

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

  group('Login screen', () {
    testWidgets('rejects invalid email before attempting sign-in', (
      tester,
    ) async {
      final auth = _FakeAuthService();
      await tester.pumpWidget(_loginApp(auth));

      await tester.enterText(find.byType(TextFormField).first, 'not-an-email');
      await tester.enterText(find.byType(TextFormField).last, 'password123');
      await tester.tap(find.text('Sign in'));
      await tester.pumpAndSettle();

      expect(find.text('Enter a valid email address.'), findsOneWidget);
      expect(auth.signInAttempts, 0);
    });

    testWidgets('sends a password-reset request for the entered email', (
      tester,
    ) async {
      final auth = _FakeAuthService();
      await tester.pumpWidget(_loginApp(auth));

      await tester.enterText(
        find.byType(TextFormField).first,
        'learner@example.com',
      );
      await tester.tap(find.text('Forgot password?'));
      await tester.pumpAndSettle();

      expect(auth.resetEmails, ['learner@example.com']);
      expect(find.textContaining('If an account exists'), findsOneWidget);
    });
  });

  // Use mock responses so these tests don't change real notes.
  group('Firebase Notes API', () {
    test('GET reads notes from the user database path', () async {
      final note = _note(id: 7, title: 'HTML tags');
      final requests = <http.Request>[];
      final client = MockClient((request) async {
        requests.add(request);
        return http.Response(jsonEncode({'7': _noteJson(note)}), 200);
      });
      final api = _firebaseApi(client);
      addTearDown(api.close);

      final notes = await api.fetchNotes();

      expect(requests.single.method, 'GET');
      expect(requests.single.url.path, '/users/test-user/notes.json');
      expect(requests.single.url.queryParameters['auth'], 'test-id-token');
      expect(notes, hasLength(1));
      expect(notes.single.title, 'HTML tags');
    });

    test('PUT creates a note after confirming it does not exist', () async {
      final note = _note(id: 7, title: 'HTML tags');
      final requests = <http.Request>[];
      final responses = [
        http.Response('null', 200, headers: {'etag': '"empty"'}),
        http.Response('null', 200),
      ];
      final client = MockClient((request) async {
        requests.add(request);
        return responses.removeAt(0);
      });
      final api = _firebaseApi(client);
      addTearDown(api.close);

      await api.sendChange(
        NoteChange(
          sequence: 1,
          key: _createKey,
          operation: NoteOperation.create,
          note: note,
          expectedVersion: null,
        ),
      );

      expect(requests.map((request) => request.method), ['GET', 'PUT']);
      expect(requests.last.url.path, '/users/test-user/notes/7.json');
      expect(jsonDecode(requests.last.body)['title'], 'HTML tags');
      expect(jsonDecode(requests.last.body)['lastOperation'], _createKey);
    });

    test('PUT updates a note using the Firebase ETag', () async {
      final previous = _note(id: 7, title: 'HTML tags');
      final updated = _note(id: 7, title: 'Updated HTML tags', version: 2);
      final requests = <http.Request>[];
      final responses = [
        http.Response(
          jsonEncode({..._noteJson(previous), 'lastOperation': _previousKey}),
          200,
          headers: {'etag': '"version-1"'},
        ),
        http.Response('null', 200),
      ];
      final client = MockClient((request) async {
        requests.add(request);
        return responses.removeAt(0);
      });
      final api = _firebaseApi(client);
      addTearDown(api.close);

      await api.sendChange(
        NoteChange(
          sequence: 2,
          key: _createKey,
          operation: NoteOperation.update,
          note: updated,
          expectedVersion: 1,
        ),
      );

      expect(requests.map((request) => request.method), ['GET', 'PUT']);
      expect(requests.last.url.path, '/users/test-user/notes/7.json');
      expect(requests.last.headers['if-match'], '"version-1"');
      expect(jsonDecode(requests.last.body)['title'], 'Updated HTML tags');
      expect(jsonDecode(requests.last.body)['version'], 2);
    });

    test('DELETE removes a note only after its version is checked', () async {
      final note = _note(id: 7, title: 'HTML tags');
      final requests = <http.Request>[];
      final responses = [
        http.Response(
          jsonEncode({..._noteJson(note), 'lastOperation': _previousKey}),
          200,
          headers: {'etag': '"version-1"'},
        ),
        http.Response('null', 200),
      ];
      final client = MockClient((request) async {
        requests.add(request);
        return responses.removeAt(0);
      });
      final api = _firebaseApi(client);
      addTearDown(api.close);

      await api.sendChange(
        NoteChange(
          sequence: 3,
          key: _createKey,
          operation: NoteOperation.delete,
          note: note,
          expectedVersion: 1,
        ),
      );

      expect(requests.map((request) => request.method), ['GET', 'DELETE']);
      expect(requests.last.url.path, '/users/test-user/notes/7.json');
      expect(requests.last.headers['if-match'], '"version-1"');
    });
  });
}

Widget _loginApp(_FakeAuthService auth) => MaterialApp(
  home: LoginScreen(authService: auth, onRegister: () {}),
);

StudyNote _note({required int id, required String title, int version = 1}) =>
    StudyNote(
      id: id,
      topicId: 'html',
      title: title,
      body: 'A note about web development.',
      version: version,
    );

Map<String, Object?> _noteJson(StudyNote note) => {
  ...note.toJson(),
  'version': note.version,
};

FirebaseNotesApi _firebaseApi(http.Client client) => FirebaseNotesApi(
  userId: 'test-user',
  client: client,
  auth: _FakeFirebaseAuth(),
  databaseUrl: 'https://test-default-rtdb.firebaseio.com',
);

const _createKey = 'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa';
const _previousKey = 'bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb';

class _FakeAuthService implements FirebaseAuthService {
  int signInAttempts = 0;
  final resetEmails = <String>[];

  @override
  bool get supportsGoogleSignIn => false;

  @override
  Future<void> signIn({required String email, required String password}) async {
    signInAttempts++;
  }

  @override
  Future<void> sendPasswordResetEmail({required String email}) async {
    resetEmails.add(email);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeFirebaseAuth implements FirebaseAuth {
  @override
  User? get currentUser => _FakeFirebaseUser();

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeFirebaseUser implements User {
  @override
  String get uid => 'test-user';

  @override
  bool get isAnonymous => false;

  @override
  Future<String?> getIdToken([bool forceRefresh = false]) async =>
      'test-id-token';

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
