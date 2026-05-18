import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';
import '../domain/app_user.dart';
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
    // Simulate network round-trip.
    await Future.delayed(const Duration(milliseconds: 700));
    final key = username.toLowerCase().trim();
    final entry = _demoUsers[key];
    if (entry == null || entry.password != password) {
      throw Exception('Invalid username or password');
    }
    final user = AppUser(id: 'user_$key', username: key, role: entry.role);
    await _persistSession(user);
    return user;
  }

  Future<AppUser> register({
    required String username,
    required String password,
    required UserRole role,
  }) async {
    await Future.delayed(const Duration(milliseconds: 700));
    final key = username.toLowerCase().trim();
    if (key.isEmpty || password.length < 6) {
      throw Exception('Username must not be empty and password must be at least 6 characters');
    }
    // In demo mode, registration always succeeds (no server-side persistence).
    final user = AppUser(
      id: 'user_${key}_${DateTime.now().millisecondsSinceEpoch}',
      username: key,
      role: role,
    );
    await _persistSession(user);
    return user;
  }

  Future<AppUser?> restoreSession() async {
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
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_sessionKey);
  }

  Future<void> _persistSession(AppUser user) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_sessionKey, jsonEncode(user.toJson()));
  }
}
