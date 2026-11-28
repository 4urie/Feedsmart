import 'dart:async';

import 'package:feedsmart/app/app_router.dart';
import 'package:feedsmart/app/app_theme.dart';
import 'package:feedsmart/features/auth/data/auth_repository.dart';
import 'package:feedsmart/features/auth/domain/app_user.dart';
import 'package:feedsmart/features/auth/domain/login_failure.dart';
import 'package:feedsmart/features/auth/domain/password_policy.dart';
import 'package:feedsmart/features/auth/domain/user_role.dart';
import 'package:feedsmart/features/auth/presentation/auth_providers.dart';
import 'package:feedsmart/features/auth/presentation/login_error_message.dart';
import 'package:feedsmart/features/auth/presentation/login_screen.dart';
import 'package:feedsmart/features/auth/presentation/verify_registration_email_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:supabase_flutter/supabase_flutter.dart';

class _LoginRepository extends AuthRepository {
  int calls = 0;
  Completer<AppUser> result = Completer<AppUser>();

  @override
  Future<AppUser?> restoreSession() async => null;

  @override
  Future<AppUser> login(String username, String password) {
    calls++;
    return result.future;
  }
}

class _RegistrationRepository extends AuthRepository {
  int resendCalls = 0;
  static const email = 'caretaker@example.com';

  @override
  Future<AppUser?> restoreSession() async => null;

  @override
  Future<AppUser?> register({
    required String username,
    required String password,
    required UserRole role,
  }) async {
    expect(username, email);
    return null;
  }

  @override
  Future<void> resendRegistrationCode(String address) async {
    expect(address, email);
    resendCalls++;
  }

  @override
  Future<AppUser> verifyRegistrationEmail(String address, String code) async {
    expect(address, email);
    if (code != '123456') {
      throw const AuthException('Private server error', code: 'otp_expired');
    }
    return const AppUser(
      id: 'verified-user',
      username: email,
      role: UserRole.caretaker,
      permissions: {},
    );
  }
}

class _RecoveryRepository extends AuthRepository {
  int sent = 0;
  int attempts = 0;

  @override
  Future<AppUser?> restoreSession() async => null;

  @override
  Future<void> requestPasswordReset(String email) async {
    expect(email, 'caretaker@example.com');
    sent++;
  }

  @override
  Future<void> resetPassword(String email, String code, String password) async {
    expect(email, 'caretaker@example.com');
    expect(password, 'New-pass1!');
    attempts++;
    if (code != '123456') {
      throw const AuthException('Private server error', code: 'otp_expired');
    }
  }
}

class _CaretakerActivationRepository extends AuthRepository {
  int attempts = 0;

  @override
  Future<AppUser?> restoreSession() async => null;

  @override
  Future<void> activateCaretaker({
    required String email,
    required String temporaryPassword,
    required String password,
  }) async {
    expect(email, 'caretaker@example.com');
    expect(password, 'New-pass1!');
    attempts++;
    if (temporaryPassword != 'Temporary1!') {
      throw StateError('The temporary password is invalid or expired.');
    }
  }
}

void main() {
  test('new passwords require eight characters and every character type', () {
    for (final password in [
      'Aab1!',
      'lower123!',
      'UPPER123!',
      'NoNumber!',
      'NoSymbol1',
    ]) {
      expect(
        validateNewPassword(password),
        passwordRequirements,
        reason: password,
      );
    }
    expect(validateNewPassword('Good123!'), isNull);
  });

  testWidgets('Caretaker activation requires a new password before sign-in', (
    tester,
  ) async {
    final repo = _CaretakerActivationRepository();
    final container = ProviderContainer(
      overrides: [authRepositoryProvider.overrideWithValue(repo)],
    );
    addTearDown(container.dispose);
    final router = container.read(appRouterProvider);
    addTearDown(router.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp.router(theme: AppTheme.light, routerConfig: router),
      ),
    );
    await tester.pumpAndSettle();
    router.go('/activate-caretaker', extra: 'caretaker@example.com');
    await tester.pumpAndSettle();

    final fields = find.byType(TextFormField);
    void confirm() =>
        tester.widget<TextField>(find.byType(TextField).last).onSubmitted!('');
    await tester.enterText(fields.at(1), 'New-pass1!');
    await tester.enterText(fields.at(2), 'New-pass1!');
    await tester.enterText(fields.at(3), 'New-pass1!');
    confirm();
    await tester.pumpAndSettle();
    expect(repo.attempts, 0);
    expect(find.text('Choose a different password'), findsOneWidget);

    await tester.enterText(fields.at(1), 'Expired1!');
    confirm();
    await tester.pumpAndSettle();
    expect(find.textContaining('invalid or expired'), findsOneWidget);
    expect(container.read(currentUserProvider), isNull);

    await tester.enterText(fields.at(1), 'Temporary1!');
    confirm();
    await tester.pumpAndSettle();
    expect(repo.attempts, 2);
    expect(find.textContaining('Account activated'), findsOneWidget);
    expect(container.read(currentUserProvider), isNull);

    await tester.tap(find.text('Back to sign in'));
    await tester.pumpAndSettle();
    expect(find.byType(LoginScreen), findsOneWidget);
  });

  testWidgets(
    'password recovery rejects invalid codes and returns to sign in',
    (tester) async {
      final repo = _RecoveryRepository();
      final container = ProviderContainer(
        overrides: [authRepositoryProvider.overrideWithValue(repo)],
      );
      addTearDown(container.dispose);
      final router = container.read(appRouterProvider);
      addTearDown(router.dispose);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp.router(
            theme: AppTheme.light,
            routerConfig: router,
          ),
        ),
      );
      await tester.pumpAndSettle();
      router.go('/forgot-password', extra: 'caretaker@example.com');
      await tester.pumpAndSettle();

      await tester.tap(find.text('Send reset code'));
      await tester.pumpAndSettle();
      expect(repo.sent, 1);
      final fields = find.byType(TextFormField);
      await tester.enterText(fields.at(0), '000000');
      await tester.enterText(fields.at(1), 'New-pass1!');
      await tester.enterText(fields.at(2), 'mismatch');
      await tester.tap(find.text('Set new password'));
      await tester.pumpAndSettle();
      expect(repo.attempts, 0);
      expect(find.text('Passwords do not match'), findsOneWidget);

      await tester.enterText(fields.at(2), 'New-pass1!');
      await tester.tap(find.text('Set new password'));
      await tester.pumpAndSettle();
      expect(find.textContaining('invalid or has expired'), findsOneWidget);
      expect(container.read(currentUserProvider), isNull);

      await tester.tap(find.text('Resend code'));
      await tester.pumpAndSettle();
      expect(repo.sent, 2);
      await tester.enterText(fields.at(0), '123456');
      await tester.tap(find.text('Set new password'));
      await tester.pumpAndSettle();
      expect(repo.attempts, 2);
      expect(find.textContaining('Password updated'), findsOneWidget);
      expect(container.read(currentUserProvider), isNull);

      await tester.tap(find.text('Back to sign in'));
      await tester.pumpAndSettle();
      expect(find.byType(LoginScreen), findsOneWidget);
    },
  );

  testWidgets('registration waits for a valid code before opening the app', (
    tester,
  ) async {
    final repo = _RegistrationRepository();
    final container = ProviderContainer(
      overrides: [authRepositoryProvider.overrideWithValue(repo)],
    );
    addTearDown(container.dispose);
    final router = container.read(appRouterProvider);
    addTearDown(router.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp.router(theme: AppTheme.light, routerConfig: router),
      ),
    );
    await tester.pumpAndSettle();
    router.go('/register');
    await tester.pumpAndSettle();

    final fields = find.byType(TextFormField);
    await tester.enterText(fields.at(0), _RegistrationRepository.email);
    await tester.enterText(fields.at(1), 'Demo-pass1!');
    await tester.enterText(fields.at(2), 'Demo-pass1!');
    tester.widget<TextField>(find.byType(TextField).last).onSubmitted!('');
    await tester.pumpAndSettle();
    expect(find.byType(VerifyRegistrationEmailScreen), findsOneWidget);
    expect(container.read(currentUserProvider), isNull);

    final verify = find.widgetWithText(FilledButton, 'Verify email');
    await tester.enterText(fields, '000000');
    await tester.tap(verify);
    await tester.pumpAndSettle();
    expect(find.textContaining('invalid or has expired'), findsOneWidget);
    expect(container.read(currentUserProvider), isNull);

    await tester.tap(find.text('Resend code'));
    await tester.pumpAndSettle();
    expect(repo.resendCalls, 1);
    expect(
      tester.widget<TextField>(find.byType(TextField)).controller!.text,
      '',
    );

    await tester.enterText(fields, '123456');
    await tester.tap(verify);
    await tester.pump();
    expect(container.read(currentUserProvider)?.id, 'verified-user');
    expect(router.routeInformationProvider.value.uri.path, '/app/dashboard');
  });

  test('login errors use safe, actionable messages', () {
    const sensitive = 'secret-key database=private https://private.example';
    final cases = <Object, String>{
      const AuthException(sensitive, code: 'invalid_credentials'): 'Incorrect',
      LoginFailure.invalidCredentials: 'Incorrect',
      const AuthException(sensitive, code: 'email_not_confirmed'):
          'confirm your email',
      const AuthException(sensitive, code: 'email_address_invalid'):
          'email address',
      const AuthException(sensitive, statusCode: '429'): 'Too many',
      const AuthException(sensitive, code: 'request_timeout'):
          'internet connection',
      AuthRetryableFetchException(message: sensitive): 'internet connection',
      http.ClientException(sensitive): 'internet connection',
      TimeoutException(sensitive): 'internet connection',
      LoginFailure.accountDisabled: 'administrator',
      const AuthException(sensitive, code: 'unexpected_failure'):
          "couldn't sign you in",
      Exception(sensitive): "couldn't sign you in",
      const PostgrestException(message: sensitive): "couldn't sign you in",
    };
    for (final entry in cases.entries) {
      final message = loginErrorMessage(entry.key);
      expect(message, contains(entry.value));
      expect(message, isNot(contains(sensitive)));
    }
  });

  testWidgets(
    'login stays visible, blocks duplicates, and recovers after failure',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final repo = _LoginRepository();
      final container = ProviderContainer(
        overrides: [authRepositoryProvider.overrideWithValue(repo)],
      );
      addTearDown(container.dispose);
      final router = container.read(appRouterProvider);
      addTearDown(router.dispose);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp.router(
            theme: AppTheme.light,
            routerConfig: router,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byType(LoginScreen), findsOneWidget);

      await tester.enterText(find.byType(TextFormField).first, '');
      await tester.tap(find.text('Sign In'));
      await tester.pump();
      expect(find.text('Enter your username or email'), findsOneWidget);
      expect(repo.calls, 0);
      await tester.enterText(find.byType(TextFormField).first, 'admin');
      await tester.enterText(find.byType(TextFormField).last, 'wrong-password');

      final submit = tester
          .widget<TextField>(find.byType(TextField).last)
          .onSubmitted!;
      submit('wrong-password');
      submit('wrong-password');
      await container
          .read(authNotifierProvider.notifier)
          .login('admin', 'wrong-password');
      await tester.pump();
      expect(repo.calls, 1);
      expect(find.byType(LoginScreen), findsOneWidget);
      expect(find.text('Signing in...'), findsOneWidget);
      expect(
        tester.widget<FilledButton>(find.byType(FilledButton)).onPressed,
        isNull,
      );

      repo.result.completeError(
        const AuthException(
          'private backend details',
          code: 'email_not_confirmed',
        ),
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('confirm your email'), findsOneWidget);
      expect(find.textContaining('private backend details'), findsNothing);
      expect(
        tester.widget<FilledButton>(find.byType(FilledButton)).onPressed,
        isNotNull,
      );
      expect(tester.takeException(), isNull);

      repo.result = Completer<AppUser>();
      await tester.tap(find.text('Sign In'));
      await tester.pump();
      expect(repo.calls, 2);
      expect(find.textContaining('confirm your email'), findsNothing);
      repo.result.completeError(Exception('sensitive database details'));
      await tester.pumpAndSettle();
      expect(find.textContaining("couldn't sign you in"), findsOneWidget);
      expect(find.textContaining('sensitive database details'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );
}
