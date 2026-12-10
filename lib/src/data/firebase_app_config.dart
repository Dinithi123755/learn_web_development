import 'package:firebase_core/firebase_core.dart';

class FirebaseAppConfig {
  static const googleWebClientId = String.fromEnvironment(
    'FIREBASE_GOOGLE_WEB_CLIENT_ID',
    defaultValue: '857742198908-e7g1p6jthr9pg4tk3civ5ub8ovd5fai8.apps.googleusercontent.com',
  );

  // Public Firebase Android app configuration. Build defines can override it.
  static const projectId = String.fromEnvironment(
    'FIREBASE_PROJECT_ID',
    defaultValue: 'web-development-app-3dc38',
  );
  static const apiKey = String.fromEnvironment(
    'FIREBASE_API_KEY',
    defaultValue: 'AIzaSyBOz8H86EzpYSs-WBqNsiQraGKg6uBJok0',
  );
  static const appId = String.fromEnvironment(
    'FIREBASE_APP_ID',
    defaultValue: '1:857742198908:android:108f0c36eec5a012cce1f9',
  );
  static const messagingSenderId = String.fromEnvironment(
    'FIREBASE_MESSAGING_SENDER_ID',
    defaultValue: '857742198908',
  );
  static const databaseUrl = String.fromEnvironment(
    'FIREBASE_DATABASE_URL',
    defaultValue: 'https://web-development-app-3dc38-default-rtdb.asia-southeast1.firebasedatabase.app',
  );

  static bool get isConfigured =>
      projectId.isNotEmpty &&
      apiKey.isNotEmpty &&
      appId.isNotEmpty &&
      messagingSenderId.isNotEmpty &&
      databaseUrl.isNotEmpty;

  static Future<FirebaseApp>? _initializing;

  static Future<FirebaseApp> initialize() async {
    if (!isConfigured) {
      throw StateError('Firebase app configuration is incomplete.');
    }
    final attempt = _initializing ??= Firebase.initializeApp(
      options: const FirebaseOptions(
        apiKey: apiKey,
        appId: appId,
        messagingSenderId: messagingSenderId,
        projectId: projectId,
        databaseURL: databaseUrl,
      ),
    );
    try {
      return await attempt;
    } catch (_) {
      if (identical(_initializing, attempt)) _initializing = null;
      rethrow;
    }
  }
}
