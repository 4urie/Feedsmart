import 'dart:async';
import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../../core/supabase_config.dart';
import '../domain/app_user.dart';
import '../domain/login_failure.dart';
import '../domain/password_policy.dart';
import '../domain/user_permission.dart';
import '../domain/user_role.dart';

/// Supabase authentication with local demo accounts when unconfigured.
class AuthRepository {
  static const _sessionKey = 'feedsmart_session';

  // Pre-seeded demo accounts. Key = username (lowercase).
  static final _demoUsers = <String, ({String password, UserRole role})>{
    'admin': (password: 'admin123', role: UserRole.admin),
    'caretaker': (password: 'care123', role: UserRole.caretaker),
  };

  Future<AppUser> login(String username, String password) async {
    if (SupabaseConfig.isConfigured) {
      return _loginWithSupabase(username, password);
    }

    // Simulate network round-trip.
    await Future.delayed(const Duration(milliseconds: 700));
    final key = username.toLowerCase().trim();
    final entry = _demoUsers[key];
    if (entry == null || entry.password != password) {
      throw LoginFailure.invalidCredentials;
    }
    final user = AppUser(
      id: 'user_$key',
      username: key,
      role: entry.role,
      permissions: _defaultPermissionsForRole(entry.role),
    );
    await _persistSession(user);
    return user;
  }

  /// A null result means cloud sign-up is waiting for email verification.
  Future<AppUser?> register({
    required String username,
    required String password,
    required UserRole role,
  }) async {
    final passwordError = validateNewPassword(password);
    if (passwordError != null) throw FormatException(passwordError);

    if (SupabaseConfig.isConfigured) {
      return _registerWithSupabase(username: username, password: password);
    }

    await Future.delayed(const Duration(milliseconds: 700));
    final key = username.toLowerCase().trim();
    if (key.isEmpty) throw const FormatException('Enter a username.');
    // In demo mode, registration always succeeds (no server-side persistence).
    final user = AppUser(
      id: 'user_${key}_${DateTime.now().millisecondsSinceEpoch}',
      username: key,
      role: role,
      permissions: _defaultPermissionsForRole(role),
    );
    await _persistSession(user);
    return user;
  }

  Future<AppUser?> restoreSession() async {
    if (SupabaseConfig.isConfigured) {
      return _restoreSupabaseSession();
    }

    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_sessionKey);
    if (raw == null) return null;
    try {
      return AppUser.fromJson(jsonDecode(raw) as Map<String, dynamic>);
    } catch (_) {
      return null;
    }
  }

  Future<void> logout() async {
    if (SupabaseConfig.isConfigured) {
      await SupabaseConfig.client?.auth.signOut();
    }

    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_sessionKey);
  }

  Future<AppUser?> refreshCurrentUser() async {
    if (!SupabaseConfig.isConfigured) {
      return restoreSession();
    }

    final user = await _restoreSupabaseSession();
    if (user != null) {
      await _persistSession(user);
    }
    return user;
  }

  Future<bool> hasPermission({
    required UserRole role,
    required String permissionKey,
  }) async {
    return _defaultPermissionsForRole(role).contains(permissionKey);
  }

  Future<void> _persistSession(AppUser user) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_sessionKey, jsonEncode(user.toJson()));
  }

  String _emailForUsername(String username) {
    final key = username.toLowerCase().trim();
    return key.contains('@') ? key : '$key@feedsmart.local';
  }

  Future<AppUser> _loginWithSupabase(String username, String password) async {
    final client = SupabaseConfig.client;
    if (client == null) throw Exception('Supabase is not configured');

    final response = await client.auth.signInWithPassword(
      email: _emailForUsername(username),
      password: password,
    );
    final user = response.user;
    if (user == null) throw LoginFailure.invalidCredentials;

    return _startVerifiedSession(user);
  }

  Future<AppUser> _startVerifiedSession(User user) async {
    try {
      if (user.emailConfirmedAt == null) {
        throw const AuthException(
          'Confirm your email before signing in.',
          code: 'email_not_confirmed',
        );
      }
      final appUser = await _profileForAuthUser(user.id);
      await _persistSession(appUser);
      return appUser;
    } catch (_) {
      await SupabaseConfig.client!.auth.signOut(scope: SignOutScope.local);
      rethrow;
    }
  }

  Future<AppUser?> _registerWithSupabase({
    required String username,
    required String password,
  }) async {
    final auth = SupabaseConfig.client!.auth;
    final email = username.toLowerCase().trim();
    if (!email.contains('@')) {
      throw const FormatException('Enter an email address you can access.');
    }

    final response = await auth.signUp(
      email: email,
      password: password,
      data: {'username': email},
    );
    if (response.session != null) {
      await auth.signOut(scope: SignOutScope.local);
      throw const AuthException(
        'Registration requires email confirmation to be enabled.',
        code: 'signup_confirmation_required',
      );
    }
    if (response.user == null) {
      throw const AuthException('Unable to create account');
    }
    return null;
  }

  Future<AppUser> verifyRegistrationEmail(String email, String code) async {
    final response = await SupabaseConfig.client!.auth.verifyOTP(
      email: email.toLowerCase().trim(),
      token: code,
      type: OtpType.email,
    );
    final user = response.user;
    if (user == null || response.session == null) {
      throw const AuthException('Unable to verify this email.');
    }
    return _startVerifiedSession(user);
  }

  Future<void> resendRegistrationCode(String email) async {
    await SupabaseConfig.client!.auth.resend(
      email: email.toLowerCase().trim(),
      type: OtpType.signup,
    );
  }

  Future<void> activateCaretaker({
    required String email,
    required String temporaryPassword,
    required String password,
  }) async {
    final client = SupabaseConfig.client;
    if (client == null) {
      throw StateError('Connect to Supabase to activate your account.');
    }

    try {
      await client.functions
          .invoke(
            'caretaker-invitations',
            body: {
              'action': 'activate',
              'email': email.trim().toLowerCase(),
              'temporaryPassword': temporaryPassword.trim(),
              'password': password,
            },
          )
          .timeout(const Duration(seconds: 25));
    } on FunctionException catch (error) {
      final details = error.details;
      throw StateError(
        details is Map && details['message'] is String
            ? details['message'] as String
            : 'Account activation failed. Try again.',
      );
    } on TimeoutException {
      throw StateError(
        'Activation could not be confirmed. Try signing in with your new password.',
      );
    }
  }

  Future<void> requestPasswordReset(String email) async {
    final auth = SupabaseConfig.client?.auth;
    if (auth == null) throw const AuthException('Recovery is unavailable.');
    try {
      await auth.resetPasswordForEmail(email.trim().toLowerCase());
    } on AuthException catch (error) {
      if (error.code != 'user_not_found' && error.code != 'user_banned') {
        rethrow;
      }
    }
  }

  Future<void> resetPassword(String email, String code, String password) async {
    final passwordError = validateNewPassword(password);
    if (passwordError != null) throw FormatException(passwordError);

    if (!SupabaseConfig.isConfigured) {
      throw const AuthException('Recovery is unavailable.');
    }
    // Keep the recovery session out of the app's persisted authentication state.
    final client = SupabaseClient(
      SupabaseConfig.url,
      SupabaseConfig.anonKey,
      authOptions: const AuthClientOptions(autoRefreshToken: false),
    );
    try {
      final response = await client.auth.verifyOTP(
        email: email.trim().toLowerCase(),
        token: code,
        type: OtpType.recovery,
      );
      if (response.session == null) {
        throw const AuthException(
          'Invalid recovery code.',
          code: 'otp_expired',
        );
      }
      await client.auth.updateUser(UserAttributes(password: password));
    } finally {
      await client.dispose();
    }
  }

  Future<AppUser?> _restoreSupabaseSession() async {
    final auth = SupabaseConfig.client!.auth;
    final user = auth.currentUser;
    if (user == null) return null;
    if (user.emailConfirmedAt == null) {
      await auth.signOut(scope: SignOutScope.local);
      return null;
    }
    try {
      return await _profileForAuthUser(user.id);
    } on LoginFailure {
      await auth.signOut(scope: SignOutScope.local);
      rethrow;
    }
  }

  Future<AppUser> _profileForAuthUser(String authUserId) async {
    final client = SupabaseConfig.client;
    if (client == null) throw Exception('Supabase is not configured');

    final row = await client
        .from('profiles')
        .select('id, username, role, is_active')
        .eq('id', authUserId)
        .maybeSingle();

    if (row == null) {
      throw Exception('User profile was not found');
    }
    final isActive = row['is_active'] as bool? ?? true;
    if (!isActive) {
      throw LoginFailure.accountDisabled;
    }

    final profile = Map<String, dynamic>.from(row);
    final role = UserRole.values.firstWhere(
      (r) => r.storageKey == profile['role'],
      orElse: () => throw const FormatException('Unsupported account role'),
    );
    profile['permissions'] = _defaultPermissionsForRole(role);

    return AppUser.fromJson(profile);
  }

  Set<String> _defaultPermissionsForRole(UserRole role) {
    return role == UserRole.admin
        ? UserPermission.all
        : UserPermission.caretakerDefaults;
  }
}
