import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../models/note_change.dart';
import '../models/study_note.dart';

abstract interface class NotesSource {
  String get storageKey;
  Future<List<StudyNote>> fetchNotes();
  Future<void> sendChange(NoteChange change);
  void close();
}

class NotesApi implements NotesSource {
  NotesApi({http.Client? client}) : _client = client ?? http.Client();

  final http.Client _client;

  @override
  String get storageKey => 'local-rest';

  Uri get _endpoint {
    const configuredUrl = String.fromEnvironment('NOTES_API_URL');
    if (configuredUrl.isNotEmpty) return Uri.parse(configuredUrl);
    final host = !kIsWeb && defaultTargetPlatform == TargetPlatform.android
        ? '10.0.2.2'
        : '127.0.0.1';
    return Uri.http('$host:3000', '/notes');
  }

  @override
  Future<List<StudyNote>> fetchNotes() async {
    final response = await _send(http.Request('GET', _endpoint), 200);
    try {
      final data = jsonDecode(utf8.decode(response.bodyBytes));
      if (data is! List) throw const FormatException('Expected a notes list.');
      return [for (final item in data) _parseNote(item)];
    } on FormatException {
      throw const NotesApiException(
        'The notes server sent an invalid response.',
      );
    }
  }

  @override
  Future<void> sendChange(NoteChange change) async {
    final operation = change.operation;
    final (method, status) = switch (operation) {
      NoteOperation.create => ('POST', 201),
      NoteOperation.update => ('PATCH', 200),
      NoteOperation.delete => ('DELETE', 204),
    };
    final endpoint = _endpoint;
    final uri = operation == NoteOperation.create
        ? endpoint
        : endpoint.replace(
            path:
                '${endpoint.path.replaceFirst(RegExp(r'/$'), '')}/${change.note.id}',
          );
    final request = http.Request(method, uri);
    request.headers['Idempotency-Key'] = change.key;
    final version = change.expectedVersion;
    if (version != null) {
      request.headers['If-Match'] = '"$version"';
    }
    if (operation != NoteOperation.delete) {
      final fields = change.note.toJson();
      if (operation == NoteOperation.update) fields.remove('id');
      request.headers['Content-Type'] = 'application/json; charset=utf-8';
      request.body = jsonEncode(fields);
    }
    final response = await _send(request, status);
    if (operation == NoteOperation.delete) return;
    try {
      final saved = _parseNote(jsonDecode(utf8.decode(response.bodyBytes)));
      if (saved.id != change.note.id || saved.version != change.note.version) {
        throw const FormatException('Unexpected note ID or version.');
      }
    } on FormatException {
      throw const NotesApiException(
        'The notes server sent an invalid response.',
      );
    }
  }

  Future<http.Response> _send(http.Request request, int expectedStatus) async {
    request.headers['Accept'] = 'application/json';
    final http.Response response;
    try {
      response = await _client
          .send(request)
          .then(http.Response.fromStream)
          .timeout(const Duration(seconds: 5));
    } on TimeoutException {
      throw const NotesApiException(
        'The notes server took too long to respond.',
      );
    } on http.ClientException {
      throw const NotesApiException('Could not reach the notes server.');
    }

    if (response.statusCode == expectedStatus) return response;
    final error = _serverError(response);
    throw NotesApiException(
      error ?? 'The notes server returned HTTP ${response.statusCode}.',
      rejected:
          error != null &&
          const {400, 404, 409, 412, 413, 422}.contains(response.statusCode),
    );
  }

  String? _serverError(http.Response response) {
    try {
      final data = jsonDecode(utf8.decode(response.bodyBytes));
      if (data case {'error': final String message}) return message;
    } on FormatException {
      return null;
    }
    return null;
  }

  StudyNote _parseNote(Object? item) {
    if (item is Map<String, Object?>) return StudyNote.fromJson(item);
    throw const FormatException('Expected a note object.');
  }

  @override
  void close() => _client.close();
}

class NotesApiException implements Exception {
  const NotesApiException(this.message, {this.rejected = false});

  final String message;
  final bool rejected;
}
