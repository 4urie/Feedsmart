import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../domain/password_policy.dart';
import 'auth_providers.dart';
import 'registration_error_message.dart';

class PasswordRecoveryScreen extends ConsumerStatefulWidget {
  const PasswordRecoveryScreen({super.key, this.initialEmail = ''});

  final String initialEmail;

  @override
  ConsumerState<PasswordRecoveryScreen> createState() =>
      _PasswordRecoveryScreenState();
}

class _PasswordRecoveryScreenState
    extends ConsumerState<PasswordRecoveryScreen> {
  final _form = GlobalKey<FormState>();
  late final _email = TextEditingController(text: widget.initialEmail);
  final _code = TextEditingController();
  final _password = TextEditingController();
  final _confirmation = TextEditingController();
  String? _requestedEmail;
  String? _error;
  bool _busy = false;
  bool _complete = false;

  @override
  void dispose() {
    _email.dispose();
    _code.dispose();
    _password.dispose();
    _confirmation.dispose();
    super.dispose();
  }

  Future<void> _sendCode() async {
    if (_busy) return;
    final email = _requestedEmail ?? _email.text.trim();
    if (_requestedEmail == null && !_form.currentState!.validate()) return;
    await _run(() async {
      await ref.read(authRepositoryProvider).requestPasswordReset(email);
      if (!mounted) return;
      _code.clear();
      setState(() => _requestedEmail = email);
    });
  }

  Future<void> _reset() async {
    if (_busy || !_form.currentState!.validate()) return;
    await _run(() async {
      await ref
          .read(authRepositoryProvider)
          .resetPassword(_requestedEmail!, _code.text, _password.text);
      if (!mounted) return;
      _code.clear();
      _password.clear();
      _confirmation.clear();
      setState(() => _complete = true);
    });
  }

  Future<void> _run(Future<void> Function() action) async {
    FocusScope.of(context).unfocus();
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await action();
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _error = error is AuthException && error.code == 'weak_password'
            ? 'Choose a stronger password and request a new code.'
            : registrationErrorMessage(error);
      });
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final email = _requestedEmail;
    final error = _error;

    return Scaffold(
      appBar: AppBar(
        automaticallyImplyLeading: false,
        title: Text(email == null ? 'Forgot password' : 'Reset password'),
      ),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 440),
              child: Form(
                key: _form,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (_complete) ...[
                      const Text(
                        'Password updated. Sign in with your new password.',
                      ),
                    ] else ...[
                      if (email == null) ...[
                        const Text('Enter the email address for your account.'),
                        const SizedBox(height: 16),
                        TextFormField(
                          controller: _email,
                          enabled: !_busy,
                          decoration: const InputDecoration(
                            labelText: 'Email address',
                          ),
                          keyboardType: TextInputType.emailAddress,
                          autofillHints: const [AutofillHints.email],
                          onFieldSubmitted: (_) => _sendCode(),
                          validator: (value) =>
                              RegExp(
                                r'^[^@\s]+@[^@\s]+\.[^@\s]+$',
                              ).hasMatch(value?.trim() ?? '')
                              ? null
                              : 'Enter a valid email address',
                        ),
                      ] else ...[
                        Text(
                          'If an account matches $email, a reset code has been sent. Check your inbox and spam folder.',
                        ),
                        const SizedBox(height: 16),
                        TextFormField(
                          key: const ValueKey('recovery-code'),
                          controller: _code,
                          enabled: !_busy,
                          decoration: const InputDecoration(
                            labelText: 'Reset code',
                          ),
                          keyboardType: TextInputType.number,
                          autofillHints: const [AutofillHints.oneTimeCode],
                          inputFormatters: [
                            FilteringTextInputFormatter.digitsOnly,
                          ],
                          maxLength: 6,
                          validator: (value) => value?.length == 6
                              ? null
                              : 'Enter the six-digit code',
                        ),
                        TextFormField(
                          controller: _password,
                          enabled: !_busy,
                          decoration: const InputDecoration(
                            labelText: 'New password',
                            helperText: passwordRequirements,
                            helperMaxLines: 3,
                            errorMaxLines: 3,
                          ),
                          obscureText: true,
                          autofillHints: const [AutofillHints.newPassword],
                          validator: validateNewPassword,
                        ),
                        const SizedBox(height: 12),
                        TextFormField(
                          controller: _confirmation,
                          enabled: !_busy,
                          decoration: const InputDecoration(
                            labelText: 'Confirm new password',
                          ),
                          obscureText: true,
                          onFieldSubmitted: (_) => _reset(),
                          validator: (value) => value != _password.text
                              ? 'Passwords do not match'
                              : null,
                        ),
                      ],
                      const SizedBox(height: 16),
                      if (error != null)
                        Semantics(
                          liveRegion: true,
                          child: Text(
                            error,
                            style: TextStyle(
                              color: Theme.of(context).colorScheme.error,
                            ),
                          ),
                        ),
                      if (_busy) const LinearProgressIndicator(),
                      FilledButton(
                        onPressed: _busy
                            ? null
                            : (email == null ? _sendCode : _reset),
                        child: Text(
                          email == null
                              ? 'Send reset code'
                              : 'Set new password',
                        ),
                      ),
                      if (email != null)
                        TextButton(
                          onPressed: _busy ? null : _sendCode,
                          child: const Text('Resend code'),
                        ),
                    ],
                    if (email == null)
                      TextButton(
                        onPressed: _busy
                            ? null
                            : () {
                                if (!_form.currentState!.validate()) return;
                                setState(() {
                                  _requestedEmail = _email.text.trim();
                                  _error = null;
                                });
                              },
                        child: const Text('I already have a code'),
                      ),
                    TextButton(
                      onPressed: _busy ? null : () => context.go('/login'),
                      child: const Text('Back to sign in'),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
