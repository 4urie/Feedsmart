import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';
import '../../../core/supabase_config.dart';
import '../domain/app_user.dart';
import '../domain/user_permission.dart';
import '../domain/user_role.dart';

/// Demo authentication repository.
///
/// Credentials are validated in-memory against [_demoUsers].
/// To integrate a real backend, replace [login] and [register] bodies
/// with HTTP POST calls to your auth endpoint, keeping the same signatures.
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
      throw Exception('Invalid username or password');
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

  Future<AppUser> register({
    required String username,
    required String password,
    required UserRole role,
  }) async {
    if (SupabaseConfig.isConfigured) {
      return _registerWithSupabase(
        username: username,
        password: password,
        role: role,
      );
    }

    await Future.delayed(const Duration(milliseconds: 700));
    final key = username.toLowerCase().trim();
    if (key.isEmpty || password.length < 6) {
      throw Exception(
        'Username must not be empty and password must be at least 6 characters',
      );
    }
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
    if (user == null) throw Exception('Invalid username or password');

    final appUser = await _profileForAuthUser(user.id);
    await _persistSession(appUser);
    return appUser;
  }

  Future<AppUser> _registerWithSupabase({
    required String username,
    required String password,
    required UserRole role,
  }) async {
    final client = SupabaseConfig.client;
    if (client == null) throw Exception('Supabase is not configured');

    final key = username.toLowerCase().trim();
    if (key.isEmpty || password.length < 6) {
      throw Exception(
        'Username must not be empty and password must be at least 6 characters',
      );
    }

    final response = await client.auth.signUp(
      email: _emailForUsername(key),
      password: password,
      data: {'username': key, 'role': role.storageKey},
    );
    final user = response.user;
    if (user == null) {
      throw Exception('Unable to create account');
    }

    final appUser = AppUser(
      id: user.id,
      username: key,
      role: role,
      permissions: _defaultPermissionsForRole(role),
    );
    await _persistSession(appUser);
    return appUser;
  }

  Future<AppUser?> _restoreSupabaseSession() async {
    final user = SupabaseConfig.client?.auth.currentUser;
    if (user == null) return null;

    try {
      return _profileForAuthUser(user.id);
    } catch (_) {
      return AppUser(
        id: user.id,
        username: user.email?.split('@').first ?? 'user',
        role: UserRole.caretaker,
        permissions: UserPermission.caretakerDefaults,
      );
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
      await client.auth.signOut();
      throw Exception('This account has been disabled. Contact your admin.');
    }

    final profile = Map<String, dynamic>.from(row);
    final role = UserRole.values.firstWhere(
      (r) => r.storageKey == profile['role'],
      orElse: () => UserRole.caretaker,
    );
    profile['permissions'] = await _permissionsForRole(role);

    return AppUser.fromJson(profile);
  }

  Future<Set<String>> _permissionsForRole(UserRole role) async {
    final client = SupabaseConfig.client;
    if (client == null) return _defaultPermissionsForRole(role);

    try {
      final rows = await client
          .from('role_permissions')
          .select('permission_key')
          .eq('role', role.storageKey)
          .eq('enabled', true);

      final permissions = (rows as List<dynamic>)
          .map((row) => (row as Map)['permission_key'])
          .whereType<String>()
          .toSet();

      if (permissions.isEmpty) return _defaultPermissionsForRole(role);
      return permissions;
    } catch (_) {
      return _defaultPermissionsForRole(role);
    }
  }

  Set<String> _defaultPermissionsForRole(UserRole role) {
    return role == UserRole.admin
        ? UserPermission.all
        : UserPermission.caretakerDefaults;
  }
}
