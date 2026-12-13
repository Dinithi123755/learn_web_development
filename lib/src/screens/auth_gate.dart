import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../data/firebase_app_config.dart';
import '../data/firebase_auth_service.dart';
import '../viewmodels/study_controller.dart';
import 'login_screen.dart';
import 'register_screen.dart';
import 'study_shell.dart';

class AuthGate extends StatefulWidget {
  const AuthGate({super.key});

  @override
  State<AuthGate> createState() => _AuthGateState();
}

class _AuthGateState extends State<AuthGate> {
  Future<FirebaseAuthService>? _authFuture;

  @override
  void initState() {
    super.initState();
    if (FirebaseAppConfig.isConfigured) {
      _authFuture = FirebaseAuthService.initialize();
    }
  }

  void _retry() {
    setState(() => _authFuture = FirebaseAuthService.initialize());
  }

  @override
  Widget build(BuildContext context) {
    if (!FirebaseAppConfig.isConfigured) {
      return _message('Firebase is not configured for this build.');
    }

    return FutureBuilder<FirebaseAuthService>(
      future: _authFuture,
      builder: (context, serviceSnapshot) {
        if (serviceSnapshot.hasError) {
          return _message(
            'Could not connect to Firebase. Check the app configuration and '
            'internet connection, then try again.',
            retry: _retry,
          );
        }
        final service = serviceSnapshot.data;
        if (service == null) return const _LoadingScreen();

        // Switch screens when the user signs in or out.
        return StreamBuilder<User?>(
          stream: service.userChanges,
          builder: (context, userSnapshot) {
            if (userSnapshot.hasError) {
              return _message(
                'Could not read the Firebase sign-in state.',
                retry: _retry,
              );
            }
            if (userSnapshot.connectionState == ConnectionState.waiting) {
              return const _LoadingScreen();
            }
            final user = userSnapshot.data;
            if (user == null || user.isAnonymous) {
              return _SignedOut(authService: service);
            }
            // Start a new controller when the account changes.
            return ChangeNotifierProvider(
              key: ValueKey(user.uid),
              create: (_) => StudyController(userId: user.uid)..initialise(),
              child: StudyShell(authService: service),
            );
          },
        );
      },
    );
  }

  Widget _message(String message, {VoidCallback? retry}) => Scaffold(
    body: Center(
      child: Padding(
        padding: const EdgeInsets.all(28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.cloud_off_outlined, size: 42),
            const SizedBox(height: 16),
            Text(message, textAlign: TextAlign.center),
            if (retry != null) ...[
              const SizedBox(height: 18),
              FilledButton(onPressed: retry, child: const Text('Retry')),
            ],
          ],
        ),
      ),
    ),
  );
}

class _SignedOut extends StatefulWidget {
  const _SignedOut({required this.authService});

  final FirebaseAuthService authService;

  @override
  State<_SignedOut> createState() => _SignedOutState();
}

class _SignedOutState extends State<_SignedOut> {
  bool _registering = false;

  @override
  Widget build(BuildContext context) {
    if (_registering) {
      return RegisterScreen(
        authService: widget.authService,
        onBack: () => setState(() => _registering = false),
      );
    }
    return LoginScreen(
      authService: widget.authService,
      onRegister: () => setState(() => _registering = true),
    );
  }
}

class _LoadingScreen extends StatelessWidget {
  const _LoadingScreen();

  @override
  Widget build(BuildContext context) =>
      const Scaffold(body: Center(child: CircularProgressIndicator()));
}
