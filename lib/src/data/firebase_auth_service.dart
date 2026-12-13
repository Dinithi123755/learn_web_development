import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:google_sign_in/google_sign_in.dart';

import 'firebase_app_config.dart';

class FirebaseAuthService {
  FirebaseAuthService._(this.auth);

  final FirebaseAuth auth;
  static Future<void>? _googleInitialization;

  bool get supportsGoogleSignIn =>
      !kIsWeb &&
      defaultTargetPlatform == TargetPlatform.android &&
      FirebaseAppConfig.googleWebClientId.isNotEmpty;

  Future<void> _initializeGoogle() async {
    final attempt = _googleInitialization ??= GoogleSignIn.instance.initialize(
      serverClientId: FirebaseAppConfig.googleWebClientId,
    );
    try {
      await attempt;
    } catch (_) {
      if (identical(_googleInitialization, attempt)) {
        _googleInitialization = null;
      }
      rethrow;
    }
  }

  static Future<FirebaseAuthService> initialize() async {
    final app = await FirebaseAppConfig.initialize();
    return FirebaseAuthService._(FirebaseAuth.instanceFor(app: app));
  }

  late final Stream<User?> userChanges = auth.userChanges();

  Future<void> signIn({required String email, required String password}) async {
    await auth.signInWithEmailAndPassword(
      email: email.trim(),
      password: password,
    );
  }

  Future<void> sendPasswordResetEmail({required String email}) async {
    await auth.sendPasswordResetEmail(email: email.trim());
  }

  Future<void> signInWithGoogle() async {
    if (!supportsGoogleSignIn) {
      throw StateError('Google sign-in is not configured for this build.');
    }

    await _initializeGoogle();
    final googleUser = await GoogleSignIn.instance.authenticate();
    final idToken = googleUser.authentication.idToken;
    if (idToken == null) {
      throw StateError('Google did not return an ID token.');
    }

    // Use the Google ID token to sign in to Firebase.
    final credential = GoogleAuthProvider.credential(idToken: idToken);
    final user = auth.currentUser;
    if (user != null && user.isAnonymous) {
      await user.linkWithCredential(credential);
      return;
    }
    await auth.signInWithCredential(credential);
  }

  Future<void> register({
    required String email,
    required String password,
  }) async {
    final normalizedEmail = email.trim();
    final currentUser = auth.currentUser;
    if (currentUser != null && currentUser.isAnonymous) {
      final credential = EmailAuthProvider.credential(
        email: normalizedEmail,
        password: password,
      );
      await currentUser.linkWithCredential(credential);
      return;
    }
    await auth.createUserWithEmailAndPassword(
      email: normalizedEmail,
      password: password,
    );
  }

  Future<void> signOut() async {
    final hasGoogleAccount =
        auth.currentUser?.providerData.any(
          (provider) => provider.providerId == 'google.com',
        ) ??
        false;
    try {
      if (supportsGoogleSignIn && hasGoogleAccount) {
        await _initializeGoogle();
        await GoogleSignIn.instance.signOut().timeout(
          const Duration(seconds: 4),
        );
      }
    } on Exception {
      debugPrint('Could not clear the Google account picker session.');
    } finally {
      await auth.signOut();
    }
  }
}
