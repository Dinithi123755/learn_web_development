import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:google_sign_in/google_sign_in.dart';

import '../data/firebase_auth_service.dart';

class LoginScreen extends StatefulWidget {
  const LoginScreen({
    super.key,
    required this.authService,
    required this.onRegister,
  });

  final FirebaseAuthService authService;
  final VoidCallback onRegister;

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _formKey = GlobalKey<FormState>();
  final _email = TextEditingController();
  final _password = TextEditingController();
  bool _busy = false;
  bool _googleBusy = false;
  String? _error;
  String? _notice;

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _signIn() async {
    if (_busy || !_formKey.currentState!.validate()) return;
    await _runSignIn(
      () => widget.authService.signIn(
        email: _email.text,
        password: _password.text,
      ),
    );
  }

  Future<void> _sendPasswordReset() async {
    if (_busy) return;
    final email = _email.text.trim();
    if (email.isEmpty || !email.contains('@')) {
      setState(() {
        _error = 'Enter a valid email address to reset your password.';
        _notice = null;
      });
      return;
    }

    FocusScope.of(context).unfocus();
    setState(() {
      _busy = true;
      _error = null;
      _notice = null;
    });
    try {
      await widget.authService.sendPasswordResetEmail(email: email);
      if (!mounted) return;
      setState(() => _notice = _passwordResetNotice(email));
    } on FirebaseAuthException catch (error) {
      if (!mounted) return;
      // Use the same message to keep account details private.
      if (error.code == 'user-not-found') {
        setState(() => _notice = _passwordResetNotice(email));
      } else {
        setState(
          () => _error = switch (error.code) {
            'invalid-email' => 'Enter a valid email address.',
            'too-many-requests' => 'Too many attempts. Try again later.',
            'network-request-failed' =>
              'Connect to the internet and try again.',
            _ => 'Could not send a reset email. Please try again.',
          },
        );
      }
    } catch (_) {
      if (!mounted) return;
      setState(
        () => _error = 'Could not send a reset email. Please try again.',
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  String _passwordResetNotice(String email) =>
      'If an account exists for $email, a password reset email has been sent.';

  Future<void> _runSignIn(
    Future<void> Function() signIn, {
    bool google = false,
  }) async {
    if (_busy) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _busy = true;
      _googleBusy = google;
      _error = null;
      _notice = null;
    });
    try {
      await signIn();
    } on FirebaseAuthException catch (error) {
      if (!mounted) return;
      if (google) debugPrint('Firebase Google sign-in: ${error.code}');
      final message = google
          ? _googleAuthError(error.code)
          : _friendlyError(error.code);
      setState(() => _error = message);
    } on GoogleSignInException catch (error) {
      if (!mounted) return;
      debugPrint('Android Google sign-in: ${error.code.name}');
      final message = switch (error.code) {
        GoogleSignInExceptionCode.canceled ||
        GoogleSignInExceptionCode.interrupted =>
          'Google sign-in did not finish. If you just added your account, '
              'tap Continue with Google again and choose it.',
        GoogleSignInExceptionCode.clientConfigurationError ||
        GoogleSignInExceptionCode.providerConfigurationError =>
          'Google sign-in is unavailable. You can sign in with email.',
        _ => 'Could not sign in with Google. Please try again.',
      };
      setState(() => _error = message);
    } catch (_) {
      if (!mounted) return;
      setState(() => _error = 'Could not sign in. Please try again.');
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
          _googleBusy = false;
        });
      }
    }
  }

  String _googleAuthError(String code) => switch (code) {
    'network-request-failed' => 'Connect to the internet to sign in.',
    'account-exists-with-different-credential' || 'credential-already-in-use' =>
      'This email already has an account. Use its original sign-in method.',
    'operation-not-allowed' =>
      'Google sign-in is unavailable. You can sign in with email.',
    _ => 'Could not sign in with Google. Please try again.',
  };

  String _friendlyError(String code) => switch (code) {
    'invalid-email' => 'Enter a valid email address.',
    'invalid-credential' ||
    'wrong-password' ||
    'user-not-found' => 'Email or password is incorrect.',
    'user-disabled' => 'This account has been disabled.',
    'too-many-requests' => 'Too many attempts. Try again later.',
    'network-request-failed' => 'Connect to the internet to sign in.',
    'operation-not-allowed' =>
      'Email and password sign-in is not enabled in Firebase.',
    _ => 'Could not sign in. Please try again.',
  };

  @override
  Widget build(BuildContext context) => Scaffold(
    body: SafeArea(
      child: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: Card(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Form(
                  key: _formKey,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Center(
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(16),
                          child: Image.asset('assets/web_logo.png', width: 64),
                        ),
                      ),
                      const SizedBox(height: 16),
                      Text(
                        'Welcome back',
                        textAlign: TextAlign.center,
                        style: Theme.of(context).textTheme.headlineSmall
                            ?.copyWith(fontWeight: FontWeight.w800),
                      ),
                      const SizedBox(height: 6),
                      const Text(
                        'Sign in to continue learning.',
                        textAlign: TextAlign.center,
                      ),
                      const SizedBox(height: 24),
                      TextFormField(
                        controller: _email,
                        keyboardType: TextInputType.emailAddress,
                        textInputAction: TextInputAction.next,
                        enabled: !_busy,
                        autofillHints: const [AutofillHints.username],
                        decoration: const InputDecoration(
                          labelText: 'Email',
                          prefixIcon: Icon(Icons.email_outlined),
                        ),
                        validator: (value) =>
                            !(value ?? '').trim().contains('@')
                            ? 'Enter a valid email address.'
                            : null,
                      ),
                      const SizedBox(height: 14),
                      TextFormField(
                        controller: _password,
                        obscureText: true,
                        enabled: !_busy,
                        autofillHints: const [AutofillHints.password],
                        decoration: const InputDecoration(
                          labelText: 'Password',
                          prefixIcon: Icon(Icons.lock_outline),
                        ),
                        validator: (value) => (value ?? '').isEmpty
                            ? 'Enter your password.'
                            : null,
                        onFieldSubmitted: (_) {
                          if (!_busy) _signIn();
                        },
                      ),
                      Align(
                        alignment: Alignment.centerRight,
                        child: TextButton(
                          onPressed: _busy ? null : _sendPasswordReset,
                          child: const Text('Forgot password?'),
                        ),
                      ),
                      if (_error case final String error) ...[
                        const SizedBox(height: 12),
                        Text(
                          error,
                          style: TextStyle(
                            color: Theme.of(context).colorScheme.error,
                          ),
                        ),
                      ],
                      if (_notice case final String notice) ...[
                        const SizedBox(height: 12),
                        Text(
                          notice,
                          style: TextStyle(
                            color: Theme.of(context).colorScheme.primary,
                          ),
                        ),
                      ],
                      const SizedBox(height: 20),
                      FilledButton(
                        onPressed: _busy ? null : _signIn,
                        child: _busy && !_googleBusy
                            ? const SizedBox(
                                width: 20,
                                height: 20,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              )
                            : const Text('Sign in'),
                      ),
                      if (widget.authService.supportsGoogleSignIn) ...[
                        const SizedBox(height: 12),
                        OutlinedButton(
                          onPressed: _busy
                              ? null
                              : () => _runSignIn(
                                  widget.authService.signInWithGoogle,
                                  google: true,
                                ),
                          child: _googleBusy
                              ? const SizedBox(
                                  width: 20,
                                  height: 20,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                  ),
                                )
                              : const Text('Continue with Google'),
                        ),
                      ],
                      TextButton(
                        onPressed: _busy ? null : widget.onRegister,
                        child: const Text('Create an account'),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );
}
