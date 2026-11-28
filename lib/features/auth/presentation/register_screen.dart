import '../../../shared/widgets/gradient_action.dart';
import 'package:feedsmart/shared/widgets/farm_art.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../../core/supabase_config.dart';
import '../domain/password_policy.dart';
import '../domain/user_role.dart';
import 'registration_error_message.dart';
import 'auth_providers.dart';

class RegisterScreen extends ConsumerStatefulWidget {
  const RegisterScreen({super.key});

  @override
  ConsumerState<RegisterScreen> createState() => _RegisterScreenState();
}

class _RegisterScreenState extends ConsumerState<RegisterScreen> {
  final _formKey = GlobalKey<FormState>();
  final _userCtrl = TextEditingController();
  final _passCtrl = TextEditingController();
  final _confirmCtrl = TextEditingController();
  UserRole _selectedRole = UserRole.caretaker;
  bool _obscurePass = true;
  bool _obscureConfirm = true;

  @override
  void dispose() {
    _userCtrl.dispose();
    _passCtrl.dispose();
    _confirmCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!(_formKey.currentState?.validate() ?? false)) return;
    final email = _userCtrl.text.trim();
    final needsVerification = await ref
        .read(authNotifierProvider.notifier)
        .register(
          username: email,
          password: _passCtrl.text,
          role: _selectedRole,
        );
    if (mounted && needsVerification) {
      context.go('/verify-email', extra: email);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final emailRequired = SupabaseConfig.isConfigured;

    ref.listen<AsyncValue<dynamic>>(authNotifierProvider, (_, next) {
      next.whenOrNull(
        error: (e, _) => ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(registrationErrorMessage(e)),
            backgroundColor: cs.error,
          ),
        ),
      );
    });

    final isLoading = ref.watch(authNotifierProvider).isLoading;

    return Scaffold(
      appBar: AppBar(
        leading: BackButton(onPressed: () => context.go('/login')),
        title: const Text('Create Account'),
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
                    const Center(
                      child: FarmArt(
                        FarmAsset.horizontalLogo,
                        width: 300,
                        height: 126,
                        semanticLabel: 'SwineSense logo',
                      ),
                    ),
                    const SizedBox(height: 16),
                    Center(
                      child: Text(
                        'Join SwineSense',
                        style: theme.textTheme.headlineSmall?.copyWith(
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                    const SizedBox(height: 28),
                    TextFormField(
                      controller: _userCtrl,
                      decoration: InputDecoration(
                        labelText: emailRequired ? 'Email address' : 'Username',
                        prefixIcon: Icon(
                          emailRequired
                              ? Icons.email_outlined
                              : Icons.person_outline,
                        ),
                      ),
                      keyboardType: emailRequired
                          ? TextInputType.emailAddress
                          : TextInputType.text,
                      autofillHints: emailRequired
                          ? const [AutofillHints.email]
                          : null,
                      textInputAction: TextInputAction.next,
                      validator: (value) {
                        final input = value?.trim() ?? '';
                        if (emailRequired) {
                          return RegExp(
                                r'^[^@\s]+@[^@\s]+\.[^@\s]+$',
                              ).hasMatch(input)
                              ? null
                              : 'Enter a valid email address';
                        }
                        return input.isEmpty ? 'Enter a username' : null;
                      },
                    ),
                    const SizedBox(height: 14),
                    TextFormField(
                      controller: _passCtrl,
                      obscureText: _obscurePass,
                      decoration: InputDecoration(
                        labelText: 'Password',
                        helperText: passwordRequirements,
                        helperMaxLines: 3,
                        errorMaxLines: 3,
                        prefixIcon: const Icon(Icons.lock_outline),
                        suffixIcon: IconButton(
                          icon: Icon(
                            _obscurePass
                                ? Icons.visibility_outlined
                                : Icons.visibility_off_outlined,
                          ),
                          onPressed: () =>
                              setState(() => _obscurePass = !_obscurePass),
                        ),
                      ),
                      textInputAction: TextInputAction.next,
                      validator: validateNewPassword,
                    ),
                    const SizedBox(height: 14),
                    TextFormField(
                      controller: _confirmCtrl,
                      obscureText: _obscureConfirm,
                      decoration: InputDecoration(
                        labelText: 'Confirm Password',
                        prefixIcon: const Icon(Icons.lock_outline),
                        suffixIcon: IconButton(
                          icon: Icon(
                            _obscureConfirm
                                ? Icons.visibility_outlined
                                : Icons.visibility_off_outlined,
                          ),
                          onPressed: () => setState(
                            () => _obscureConfirm = !_obscureConfirm,
                          ),
                        ),
                      ),
                      textInputAction: TextInputAction.done,
                      onFieldSubmitted: (_) => _submit(),
                      validator: (v) =>
                          v != _passCtrl.text ? 'Passwords do not match' : null,
                    ),
                    const SizedBox(height: 16),

                    if (!emailRequired) ...[
                      Text(
                        'Role',
                        style: theme.textTheme.labelMedium?.copyWith(
                          color: cs.onSurfaceVariant,
                        ),
                      ),
                      const SizedBox(height: 8),
                      SegmentedButton<UserRole>(
                        segments: UserRole.values
                            .map(
                              (r) => ButtonSegment<UserRole>(
                                value: r,
                                label: Text(r.label),
                                icon: Icon(
                                  r == UserRole.admin
                                      ? Icons.admin_panel_settings_outlined
                                      : Icons.person_outline,
                                ),
                              ),
                            )
                            .toList(),
                        selected: {_selectedRole},
                        onSelectionChanged: (s) =>
                            setState(() => _selectedRole = s.first),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        _selectedRole.description,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: cs.onSurfaceVariant,
                        ),
                      ),
                    ],
                    const SizedBox(height: 28),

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
                          : const Icon(Icons.how_to_reg),
                      label: const Text('Create Account'),
                    ),
                    const SizedBox(height: 12),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Text(
                          'Already have an account?',
                          style: theme.textTheme.bodySmall,
                        ),
                        TextButton(
                          onPressed: () => context.go('/login'),
                          child: const Text('Sign In'),
                        ),
                      ],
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
