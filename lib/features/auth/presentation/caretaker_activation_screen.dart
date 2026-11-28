import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../domain/password_policy.dart';
import 'auth_providers.dart';

class CaretakerActivationScreen extends ConsumerStatefulWidget {
  const CaretakerActivationScreen({super.key, this.initialEmail = ''});

  final String initialEmail;

  @override
  ConsumerState<CaretakerActivationScreen> createState() =>
      _CaretakerActivationScreenState();
}

class _CaretakerActivationScreenState
    extends ConsumerState<CaretakerActivationScreen> {
  final _form = GlobalKey<FormState>();
  late final _email = TextEditingController(text: widget.initialEmail);
  final _temporaryPassword = TextEditingController();
  final _password = TextEditingController();
  final _confirmation = TextEditingController();
  bool _busy = false;
  bool _activated = false;
  String? _error;

  @override
  void dispose() {
    _email.dispose();
    _temporaryPassword.dispose();
    _password.dispose();
    _confirmation.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_busy || !_form.currentState!.validate()) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ref
          .read(authRepositoryProvider)
          .activateCaretaker(
            email: _email.text.trim(),
            temporaryPassword: _temporaryPassword.text.trim(),
            password: _password.text,
          );
      if (!mounted) return;
      _temporaryPassword.clear();
      _password.clear();
      _confirmation.clear();
      setState(() => _activated = true);
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _error = error is StateError
            ? error.message
            : 'Could not activate the account. Check your connection and try again.';
      });
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final error = _error;
    return Scaffold(
      appBar: AppBar(title: const Text('Activate Caretaker account')),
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
                    if (_activated)
                      const Text(
                        'Account activated. Sign in with your new password.',
                      )
                    else ...[
                      const Text(
                        'Enter the temporary password from your invitation email and choose a new password.',
                      ),
                      const SizedBox(height: 16),
                      TextFormField(
                        controller: _email,
                        enabled: !_busy,
                        decoration: const InputDecoration(
                          labelText: 'Email address',
                        ),
                        keyboardType: TextInputType.emailAddress,
                        autofillHints: const [AutofillHints.email],
                        validator: (value) =>
                            RegExp(
                              r'^[^@\s]+@[^@\s]+\.[^@\s]+$',
                            ).hasMatch(value?.trim() ?? '')
                            ? null
                            : 'Enter a valid email address',
                      ),
                      const SizedBox(height: 12),
                      TextFormField(
                        controller: _temporaryPassword,
                        enabled: !_busy,
                        decoration: const InputDecoration(
                          labelText: 'Temporary password',
                        ),
                        obscureText: true,
                        validator: (value) => (value?.trim().isEmpty ?? true)
                            ? 'Enter your temporary password'
                            : null,
                      ),
                      const SizedBox(height: 12),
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
                        validator: (value) =>
                            validateNewPassword(value) ??
                            (value == _temporaryPassword.text.trim()
                                ? 'Choose a different password'
                                : null),
                      ),
                      const SizedBox(height: 12),
                      TextFormField(
                        controller: _confirmation,
                        enabled: !_busy,
                        decoration: const InputDecoration(
                          labelText: 'Confirm new password',
                        ),
                        obscureText: true,
                        onFieldSubmitted: (_) => _submit(),
                        validator: (value) => value == _password.text
                            ? null
                            : 'Passwords do not match',
                      ),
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
                        onPressed: _busy ? null : _submit,
                        child: const Text('Activate account'),
                      ),
                    ],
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
