import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../data/auth_repository.dart';
import '../../notifications/data/temperature_push_service.dart';
import '../domain/app_user.dart';
import '../domain/user_role.dart';

final authRepositoryProvider = Provider<AuthRepository>(
  (_) => AuthRepository(),
);

/// Manages authentication state across the app lifecycle.
///
/// State is [AsyncValue<AppUser?>]:
///   - AsyncLoading → session restore in progress (shown on SplashScreen)
///   - AsyncData(null) → logged out
///   - AsyncData(user) → authenticated
///   - AsyncError → login/register failure
class AuthNotifier extends StateNotifier<AsyncValue<AppUser?>> {
  final AuthRepository _repo;

  AuthNotifier(this._repo) : super(const AsyncLoading()) {
    _restoreSession();
  }

  Future<void> _restoreSession() async {
    try {
      final user = await _repo.restoreSession();
      if (mounted) state = AsyncData(user);
    } catch (_) {
      // Treat restore failures as logged out so the router can leave splash.
      if (mounted) state = const AsyncData(null);
    }
  }

  Future<void> login(String username, String password) async {
    if (state.isLoading) return;
    state = const AsyncLoading();
    try {
      final user = await _repo.login(username, password);
      if (mounted) state = AsyncData(user);
    } catch (e, st) {
      if (mounted) state = AsyncError(e, st);
    }
  }

  Future<bool> register({
    required String username,
    required String password,
    required UserRole role,
  }) async {
    if (state.isLoading) return false;
    state = const AsyncLoading();
    try {
      final user = await _repo.register(
        username: username,
        password: password,
        role: role,
      );
      if (mounted) state = AsyncData(user);
      return user == null;
    } catch (e, st) {
      if (mounted) state = AsyncError(e, st);
      return false;
    }
  }

  Future<void> verifyRegistrationEmail(String email, String code) async {
    final user = await _repo.verifyRegistrationEmail(email, code);
    if (mounted) state = AsyncData(user);
  }

  Future<void> logout() async {
    // Always clear in-memory session even if prefs fails (device storage edge cases).
    try {
      try {
        await TemperaturePushService.instance.signOut();
      } catch (_) {
        // Notification cleanup must never prevent signing out.
      }
      await _repo.logout();
    } finally {
      if (mounted) state = const AsyncData(null);
    }
  }

  Future<AppUser?> refreshCurrentUser() async {
    try {
      final user = await _repo.refreshCurrentUser();
      if (mounted) state = AsyncData(user);
      return user;
    } catch (_) {
      return null;
    }
  }
}

final authNotifierProvider =
    StateNotifierProvider<AuthNotifier, AsyncValue<AppUser?>>(
      (ref) => AuthNotifier(ref.watch(authRepositoryProvider)),
    );

/// Convenience: the current signed-in user, or null if logged out / loading / error.
///
/// Uses [AsyncValue.maybeWhen] so `AsyncData(null)` after sign-out is treated as
/// "no user". [AsyncValue.valueOrNull] can conflate states across Riverpod versions.
final currentUserProvider = Provider<AppUser?>((ref) {
  return ref
      .watch(authNotifierProvider)
      .maybeWhen(data: (user) => user, orElse: () => null);
});

/// Theme mode held in state (toggled from SettingsScreen).
final themeModeProvider = StateProvider<int>(
  (_) => 1,
); // 0=system,1=light,2=dark
