import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:http/io_client.dart';

import '../models/note_change.dart';
import '../models/study_note.dart';
import 'firebase_app_config.dart';
import 'notes_api.dart';

class FirebaseRestNotesApi implements NotesSource {
  FirebaseRestNotesApi({required this.userId, this._client, this._auth});

  static const defaultServerAddress = '192.168.43.120';
  static const _projectId = FirebaseAppConfig.projectId;
  static const _certificateAsset = 'assets/notes_api_certificate.pem';

  final String userId;
  http.Client? _client;
  FirebaseAuth? _auth;
  bool _closed = false;
  Future<String?> Function()? loadServerAddress;

  @override
  String get storageKey =>
      'firebase-rest:$_projectId:$userId:${FirebaseAppConfig.databaseUrl}';

  static bool isValidServerAddress(String value) {
    if (value == 'localhost') return true;
    final octets = value.split('.');
    if (octets.length == 4) {
      final values = octets.map(int.tryParse).toList();
      return values.every((part) => part != null && part >= 0 && part <= 255);
    }
    return RegExp(
      r'^(?=.{1,253}$)[A-Za-z0-9](?:[A-Za-z0-9-]{0,61}[A-Za-z0-9])?(?:\.[A-Za-z0-9](?:[A-Za-z0-9-]{0,61}[A-Za-z0-9])?)*$',
    ).hasMatch(value);
  }

  static String _normalisePem(String pem) => pem
      .replaceAll('-----BEGIN CERTIFICATE-----', '')
      .replaceAll('-----END CERTIFICATE-----', '')
      .replaceAll(RegExp(r'\s'), '');

  Future<http.Client> _openClient() async {
    final existing = _client;
    if (existing != null) return existing;
    final expected = _normalisePem(
      await rootBundle.loadString(_certificateAsset),
    );
    final ioClient = HttpClient()
      ..badCertificateCallback = (certificate, host, port) =>
          _normalisePem(certificate.pem) == expected;
    return _client = IOClient(ioClient);
  }

  User _requireCurrentUser() {
    final user = _auth?.currentUser;
    if (_closed || user == null || user.isAnonymous || user.uid != userId) {
      throw const NotesApiException('Your notes session has ended.');
    }
    return user;
  }

  Future<FirebaseAuth> _openAuth() async {
    final app = await FirebaseAppConfig.initialize();
    return FirebaseAuth.instanceFor(app: app);
  }

  Future<Uri> _notesUrl([int? id]) async {
    // Use the server address saved in Profile if available.
    final address = (await loadServerAddress?.call() ?? defaultServerAddress)
        .trim();
    if (!isValidServerAddress(address)) {
      throw const NotesApiException(
        'Enter the laptop IP address in Profile before syncing notes.',
      );
    }
    final path = '/users/${Uri.encodeComponent(userId)}/notes';
    return Uri.https('$address:3000', id == null ? path : '$path/$id');
  }

  Future<http.Request> _authenticatedRequest(String method, Uri uri) async {
    _auth ??= await _openAuth();
    final user = _requireCurrentUser();
    final token = await user.getIdToken().timeout(const Duration(seconds: 5));
    _requireCurrentUser();
    if (token == null) {
      throw const NotesApiException('Could not sign in to Firebase.');
    }
    return http.Request(method, uri)
      ..headers['Authorization'] = 'Bearer $token'
      ..headers['Accept'] = 'application/json';
  }

  @override
  Future<List<StudyNote>> fetchNotes() async {
    final request = await _authenticatedRequest('GET', await _notesUrl());
    final response = await _send(request, 200);
    try {
      final data = jsonDecode(utf8.decode(response.bodyBytes));
      if (data == null) return [];
      if (data is Map<String, Object?>) {
        return [for (final note in data.values) _parseNote(note)];
      }
      throw const FormatException('Expected a notes object.');
    } on FormatException {
      throw const NotesApiException('The Notes API sent an invalid response.');
    }
  }

  @override
  Future<void> sendChange(NoteChange change) async {
    final operation = change.operation;
    final (method, expectedStatus) = switch (operation) {
      NoteOperation.create => ('POST', 201),
      NoteOperation.update => ('PATCH', 200),
      NoteOperation.delete => ('DELETE', 204),
    };
    final id = operation == NoteOperation.create ? null : change.note.id;
    final request = await _authenticatedRequest(method, await _notesUrl(id));
    // Reuse the same key when retrying a change.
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
    final response = await _send(request, expectedStatus);
    if (operation == NoteOperation.delete) return;
    try {
      final saved = _parseNote(jsonDecode(utf8.decode(response.bodyBytes)));
      if (saved.id != change.note.id || saved.version != change.note.version) {
        throw const FormatException('Unexpected note ID or version.');
      }
    } on FormatException {
      throw const NotesApiException('The Notes API sent an invalid response.');
    }
  }

  Future<http.Response> _send(http.Request request, int expectedStatus) async {
    final http.Response response;
    try {
      response = await (await _openClient())
          .send(request)
          .then(http.Response.fromStream)
          .timeout(const Duration(seconds: 8));
    } on TimeoutException {
      throw const NotesApiException('The Notes API took too long to respond.');
    } on http.ClientException {
      throw const NotesApiException(
        'Could not reach the Notes API. Check the server IP and Node.js on port 3000.',
      );
    } on HandshakeException {
      throw const NotesApiException(
        'The Notes API certificate does not match this app. Run the TLS setup script and rebuild the APK.',
      );
    }
    _requireCurrentUser();
    if (response.statusCode == expectedStatus) return response;
    String? message;
    try {
      final data = jsonDecode(utf8.decode(response.bodyBytes));
      if (data case {'error': final String error}) message = error;
    } on FormatException {
      // Use the status-based message below if the body is not JSON.
    }
    throw NotesApiException(
      message ?? 'The Notes API returned HTTP ${response.statusCode}.',
      rejected:
          message != null &&
          const {400, 404, 409, 412, 413, 422}.contains(response.statusCode),
    );
  }

  StudyNote _parseNote(Object? value) {
    if (value is Map<String, Object?>) {
      try {
        return StudyNote.fromJson(value);
      } on FormatException {
        throw const NotesApiException('The Notes API sent an invalid note.');
      }
    }
    throw const NotesApiException('The Notes API sent an invalid note.');
  }

  @override
  void close() {
    _closed = true;
    _client?.close();
  }
}
