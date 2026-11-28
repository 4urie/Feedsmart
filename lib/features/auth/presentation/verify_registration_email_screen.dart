import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'auth_providers.dart';
import 'registration_error_message.dart';

class VerifyRegistrationEmailScreen extends ConsumerStatefulWidget {
  const VerifyRegistrationEmailScreen({super.key, required this.email});

  final String email;

  @override
  ConsumerState<VerifyRegistrationEmailScreen> createState() =>
      _VerifyRegistrationEmailScreenState();
}

class _VerifyRegistrationEmailScreenState
    extends ConsumerState<VerifyRegistrationEmailScreen> {
  final _code = TextEditingController();
  final _formKey = GlobalKey<FormState>();
  bool _busy = false;
  String? _message;
  bool _failed = false;

  @override
  void dispose() {
    _code.dispose();
    super.dispose();
  }

  Future<void> _verify() async {
    if (_busy || !_formKey.currentState!.validate()) return;
    await _run(
      () => ref
          .read(authNotifierProvider.notifier)
          .verifyRegistrationEmail(widget.email, _code.text),
    );
  }

  Future<void> _resend() async {
    await _run(() async {
      await ref
          .read(authRepositoryProvider)
          .resendRegistrationCode(widget.email);
      if (!mounted) return;
      _code.clear();
      setState(
        () => _message =
            'If your email is still unverified, look for a new code in your inbox.',
      );
    });
  }

  Future<void> _run(Future<void> Function() action) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _message = null;
      _failed = false;
    });
    try {
      await action();
    } catch (error) {
      if (mounted) {
        setState(() {
          _message = registrationErrorMessage(error);
          _failed = true;
        });
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final message = _message;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Verify email'),
        automaticallyImplyLeading: false,
      ),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 440),
              child: Form(
                key: _formKey,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Icon(
                      Icons.mark_email_unread_outlined,
                      size: 48,
                      color: theme.colorScheme.primary,
                    ),
                    const SizedBox(height: 16),
                    Text(
                      'Check your email',
                      textAlign: TextAlign.center,
                      style: theme.textTheme.headlineSmall,
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'Enter the code sent to ${widget.email}. Check your spam folder if you cannot find it.',
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 24),
                    TextFormField(
                      controller: _code,
                      enabled: !_busy,
                      decoration: const InputDecoration(
                        labelText: 'Verification code',
                      ),
                      keyboardType: TextInputType.number,
                      autofillHints: const [AutofillHints.oneTimeCode],
                      inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                      maxLength: 6,
                      textInputAction: TextInputAction.done,
                      onFieldSubmitted: (_) => _verify(),
                      validator: (value) => value?.length == 6
                          ? null
                          : 'Enter the six-digit code',
                    ),
                    if (message != null)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 12),
                        child: Semantics(
                          liveRegion: true,
                          child: Text(
                            message,
                            style: TextStyle(
                              color: _failed ? theme.colorScheme.error : null,
                            ),
                          ),
                        ),
                      ),
                    if (_busy) const LinearProgressIndicator(),
                    FilledButton(
                      onPressed: _busy ? null : _verify,
                      child: const Text('Verify email'),
                    ),
                    TextButton(
                      onPressed: _busy ? null : _resend,
                      child: const Text('Resend code'),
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
