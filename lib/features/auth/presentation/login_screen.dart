import '../../../shared/widgets/gradient_action.dart';
import 'package:feedsmart/shared/widgets/farm_art.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../../core/supabase_config.dart';
import 'auth_providers.dart';
import 'login_error_message.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class LoginScreen extends ConsumerStatefulWidget {
  const LoginScreen({super.key});

  @override
  ConsumerState<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends ConsumerState<LoginScreen> {
  final _formKey = GlobalKey<FormState>();
  final _userCtrl = TextEditingController();
  final _passCtrl = TextEditingController();
  bool _obscure = true;

  @override
  void initState() {
    super.initState();
    _setDefaultCredentials();
  }

  void _setDefaultCredentials() {
    if (SupabaseConfig.isConfigured) {
      _userCtrl.text = '';
      _passCtrl.text = '';
      return;
    }
    _userCtrl.text = 'admin';
    _passCtrl.text = 'admin123';
  }

  @override
  void dispose() {
    _userCtrl.dispose();
    _passCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (ref.read(authNotifierProvider).isLoading) return;
    if (!(_formKey.currentState?.validate() ?? false)) return;
    FocusScope.of(context).unfocus();
    final username = _userCtrl.text.trim();
    await ref
        .read(authNotifierProvider.notifier)
        .login(username, _passCtrl.text);
    if (!mounted) return;
    final error = ref.read(authNotifierProvider).error;
    if (username.contains('@') &&
        error is AuthException &&
        error.code == 'email_not_confirmed') {
      context.go('/verify-email', extra: username);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;

    final authState = ref.watch(authNotifierProvider);
    final isLoading = authState.isLoading;

    return Scaffold(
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
                    // ── Brand header ──────────────────────────────────────
                    const Center(
                      child: FarmArt(
                        FarmAsset.primaryLogo,
                        width: 300,
                        height: 210,
                        semanticLabel: 'SwineSense logo',
                      ),
                    ),
                    const SizedBox(height: 20),
                    Center(
                      child: Text(
                        'Welcome back',
                        style: theme.textTheme.headlineLarge?.copyWith(
                          fontWeight: FontWeight.w900,
                          color: cs.primary,
                          letterSpacing: -0.5,
                        ),
                      ),
                    ),
                    Center(
                      child: Text(
                        'Sign in to manage your farm',
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: cs.onSurfaceVariant,
                        ),
                      ),
                    ),
                    const SizedBox(height: 36),

                    // ── Form ──────────────────────────────────────────────
                    TextFormField(
                      controller: _userCtrl,
                      enabled: !isLoading,
                      decoration: const InputDecoration(
                        labelText: 'Username or email',
                        prefixIcon: Icon(Icons.person_outline),
                      ),
                      textInputAction: TextInputAction.next,
                      validator: (v) => (v == null || v.trim().isEmpty)
                          ? 'Enter your username or email'
                          : null,
                    ),
                    const SizedBox(height: 14),
                    TextFormField(
                      controller: _passCtrl,
                      enabled: !isLoading,
                      obscureText: _obscure,
                      decoration: InputDecoration(
                        labelText: 'Password',
                        prefixIcon: const Icon(Icons.lock_outline),
                        suffixIcon: IconButton(
                          icon: Icon(
                            _obscure
                                ? Icons.visibility_outlined
                                : Icons.visibility_off_outlined,
                          ),
                          onPressed: isLoading
                              ? null
                              : () => setState(() => _obscure = !_obscure),
                        ),
                      ),
                      textInputAction: TextInputAction.done,
                      onFieldSubmitted: (_) => _submit(),
                      validator: (v) =>
                          (v == null || v.isEmpty) ? 'Enter password' : null,
                    ),
                    const SizedBox(height: 24),

                    if (authState.hasError && !isLoading) ...[
                      Semantics(
                        liveRegion: true,
                        child: Container(
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: cs.errorContainer,
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Icon(
                                Icons.error_outline,
                                color: cs.onErrorContainer,
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Text(
                                  loginErrorMessage(authState.error!),
                                  style: theme.textTheme.bodyMedium?.copyWith(
                                    color: cs.onErrorContainer,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(height: 16),
                    ],

                    GradientAction(
                      onPressed: isLoading ? null : _submit,
                      icon: isLoading
                          ? const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: Colors.white,
                              ),
                            )
                          : const Icon(Icons.login),
                      label: Text(isLoading ? 'Signing in...' : 'Sign In'),
                    ),
                    if (SupabaseConfig.isConfigured)
                      TextButton(
                        onPressed: isLoading
                            ? null
                            : () {
                                final email = _userCtrl.text.trim();
                                context.go(
                                  '/forgot-password',
                                  extra: email.contains('@') ? email : '',
                                );
                              },
                        child: const Text('Forgot password?'),
                      ),
                    if (SupabaseConfig.isConfigured)
                      TextButton(
                        onPressed: isLoading
                            ? null
                            : () {
                                final email = _userCtrl.text.trim();
                                context.go(
                                  '/activate-caretaker',
                                  extra: email.contains('@') ? email : '',
                                );
                              },
                        child: const Text('Activate Caretaker account'),
                      ),
                    const SizedBox(height: 12),

                    Wrap(
                      alignment: WrapAlignment.center,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(
                          "Don't have an account?",
                          style: theme.textTheme.bodySmall,
                        ),
                        TextButton(
                          onPressed: isLoading
                              ? null
                              : () => context.go('/register'),
                          child: const Text('Register'),
                        ),
                      ],
                    ),

                    // ── Demo hint ─────────────────────────────────────────
                    const SizedBox(height: 8),
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: cs.surfaceContainerHighest,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            SupabaseConfig.isConfigured
                                ? 'Supabase accounts'
                                : 'Demo credentials',
                            style: theme.textTheme.labelSmall?.copyWith(
                              fontWeight: FontWeight.w700,
                              color: cs.onSurfaceVariant,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            SupabaseConfig.isConfigured
                                ? 'Register with your email to create a Caretaker account.'
                                : 'Admin: admin / admin123\nCaretaker: caretaker / care123',
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: cs.onSurfaceVariant,
                              fontFamily: 'monospace',
                            ),
                          ),
                        ],
                      ),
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
