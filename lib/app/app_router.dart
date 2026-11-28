import '../features/reminders/presentation/farm_reminders_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../features/auth/domain/user_permission.dart';
import '../features/auth/presentation/auth_providers.dart';
import '../features/auth/presentation/caretaker_activation_screen.dart';
import '../features/auth/presentation/login_screen.dart';
import '../features/auth/presentation/password_recovery_screen.dart';
import '../features/auth/presentation/register_screen.dart';
import '../features/auth/presentation/splash_screen.dart';
import '../features/auth/presentation/verify_registration_email_screen.dart';
import '../features/admin/presentation/admin_analytics_screen.dart';
import '../features/admin/presentation/user_management_screen.dart';
import '../features/cages/presentation/cage_detail_screen.dart';
import '../features/cages/presentation/cages_screen.dart';
import '../features/dashboard/presentation/dashboard_screen.dart';
import '../features/feeding/presentation/feeding_analytics_screen.dart';
import '../features/health/presentation/health_guide_screen.dart';
import '../features/notifications/presentation/notifications_screen.dart';
import '../features/pigs/presentation/add_edit_pig_screen.dart';
import '../features/pigs/presentation/pig_detail_screen.dart';
import '../features/pigs/presentation/pig_qr_scanner_screen.dart';
import '../features/pigs/presentation/pigs_screen.dart';
import '../features/reports/presentation/reports_screen.dart';
import '../features/sensors/presentation/feed_sensor_screen.dart';
import '../features/sensors/presentation/sensors_hub_screen.dart';
import '../features/sensors/presentation/temperature_screen.dart';
import '../features/sensors/presentation/water_sensor_screen.dart';
import '../features/settings/presentation/settings_screen.dart';
import '../features/shell/main_shell.dart';
import '../features/shell/more_screen.dart';
import '../features/app_update/data/app_update_providers.dart';
import '../features/app_update/presentation/app_update_screen.dart';

/// ChangeNotifier that bridges Riverpod auth state → GoRouter refresh.
///
/// Whenever the auth state changes (login, logout, session restore),
/// this notifier fires and GoRouter re-evaluates all redirects.
class _RouterNotifier extends ChangeNotifier {
  final Ref _ref;

  _RouterNotifier(this._ref) {
    _ref.listen<dynamic>(authNotifierProvider, (_, _) => notifyListeners());
    _ref.listen(
      appUpdateProvider.select((update) => update.requiredUpdate),
      (_, _) => notifyListeners(),
    );
  }

  String? redirect(BuildContext context, GoRouterState state) {
    final isUpdatePath = state.uri.path == '/update';
    if (_ref.read(appUpdateProvider).requiredUpdate) {
      return isUpdatePath ? null : '/update';
    }
    if (isUpdatePath) return null;
    final authValue = _ref.read(authNotifierProvider);
    final isLoading = authValue.isLoading;
    final user = authValue.valueOrNull;

    final isSplash = state.fullPath == '/splash';
    final isAuthPath =
        state.fullPath == '/login' ||
        state.fullPath == '/register' ||
        state.fullPath == '/verify-email' ||
        state.fullPath == '/forgot-password' ||
        state.fullPath == '/activate-caretaker';

    // Wait on splash only while session is being restored.
    if (isLoading) return isSplash || isAuthPath ? null : '/splash';

    // Unauthenticated: stay on login/register only; leave splash once load finishes.
    if (user == null) {
      if (isAuthPath) return null;
      return '/login';
    }

    // Authenticated: skip splash/login/register.
    if (isSplash || isAuthPath) return '/app/dashboard';

    // Admin-only paths: redirect users without the matching permission.
    final path = state.fullPath ?? '';
    if (path == '/app/more/admin' &&
        !user.can(UserPermission.viewAdminAnalytics)) {
      return '/app/dashboard';
    }
    if (path.startsWith('/app/more/admin/users') &&
        !user.can(UserPermission.manageUsers)) {
      return '/app/dashboard';
    }
    if ((path == '/app/pigs/add' || path.endsWith('/edit')) &&
        !user.can(UserPermission.managePigs)) {
      return '/app/pigs';
    }
    if (path.startsWith('/app/cages') &&
        !user.can(UserPermission.manageCages)) {
      return '/app/dashboard';
    }
    if (path.startsWith('/app/more/feeding') &&
        !user.can(UserPermission.manageFeeding)) {
      return '/app/more';
    }
    if (path.startsWith('/app/more/reports') &&
        !user.can(UserPermission.viewReports)) {
      return '/app/more';
    }
    if ((path.startsWith('/app/more/health') ||
            path.startsWith('/app/more/reminders')) &&
        !user.can(UserPermission.viewHealthGuide)) {
      return '/app/more';
    }

    return null;
  }
}

final appRouterProvider = Provider<GoRouter>((ref) {
  final notifier = _RouterNotifier(ref);

  return GoRouter(
    initialLocation: '/splash',
    refreshListenable: notifier,
    redirect: notifier.redirect,
    routes: [
      GoRoute(
        path: '/update',
        builder: (_, state) => AppUpdateScreen(
          checkOnOpen: state.uri.queryParameters['check'] == '1',
        ),
      ),
      GoRoute(path: '/splash', builder: (_, _) => const SplashScreen()),
      GoRoute(path: '/login', builder: (_, _) => const LoginScreen()),
      GoRoute(path: '/register', builder: (_, _) => const RegisterScreen()),
      GoRoute(
        path: '/activate-caretaker',
        builder: (_, state) => CaretakerActivationScreen(
          initialEmail: state.extra is String ? state.extra! as String : '',
        ),
      ),
      GoRoute(
        path: '/forgot-password',
        builder: (_, state) =>
            PasswordRecoveryScreen(initialEmail: state.extra as String? ?? ''),
      ),
      GoRoute(
        path: '/verify-email',
        redirect: (_, state) => state.extra is String ? null : '/login',
        builder: (_, state) =>
            VerifyRegistrationEmailScreen(email: state.extra! as String),
      ),

      // ── Main shell with 5 tab branches ────────────────────
      StatefulShellRoute.indexedStack(
        builder: (context, state, shell) => MainShell(navigationShell: shell),
        branches: [
          // Tab 0 – Dashboard
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/app/dashboard',
                builder: (_, _) => const DashboardScreen(),
              ),
            ],
          ),

          // Tab 1 – Pigs
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/app/pigs',
                builder: (_, state) =>
                    state.uri.queryParameters['missingQr'] == '1'
                    ? const PigDetailScreen(rfid: '')
                    : const PigsScreen(),
                routes: [
                  GoRoute(
                    path: 'add',
                    builder: (_, _) => const AddEditPigScreen(),
                  ),
                  GoRoute(
                    path: 'scan',
                    builder: (_, _) => const PigQrScannerScreen(),
                  ),
                  GoRoute(
                    path: ':rfid',
                    builder: (_, state) => PigDetailScreen(
                      rfid: Uri.decodeComponent(
                        state.pathParameters['rfid'] ?? '',
                      ),
                    ),
                    routes: [
                      GoRoute(
                        path: 'edit',
                        builder: (_, state) => AddEditPigScreen(
                          rfid: Uri.decodeComponent(
                            state.pathParameters['rfid'] ?? '',
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ],
          ),

          // Tab 2 – Cages
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/app/cages',
                builder: (_, _) => const CagesScreen(),
                routes: [
                  GoRoute(
                    path: ':id',
                    builder: (_, state) =>
                        CageDetailScreen(cageId: state.pathParameters['id']!),
                  ),
                ],
              ),
            ],
          ),

          // Tab 3 – Sensors hub
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/app/sensors',
                builder: (_, _) => const SensorsHubScreen(),
                routes: [
                  GoRoute(
                    path: 'feed',
                    builder: (_, _) => const FeedSensorScreen(),
                  ),
                  GoRoute(
                    path: 'water',
                    builder: (_, _) => const WaterSensorScreen(),
                  ),
                  GoRoute(
                    path: 'temperature',
                    builder: (_, _) => const TemperatureScreen(),
                  ),
                ],
              ),
            ],
          ),

          // Tab 4 – More (hub + sub-pages)
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/app/more',
                builder: (_, _) => const MoreScreen(),
                routes: [
                  GoRoute(
                    path: 'feeding',
                    builder: (_, _) => const FeedingAnalyticsScreen(),
                  ),
                  GoRoute(
                    path: 'reminders',
                    builder: (_, _) => const FarmRemindersScreen(),
                  ),
                  GoRoute(
                    path: 'health',
                    builder: (_, state) => HealthGuideScreen(
                      initialReminders:
                          state.uri.queryParameters['tab'] == 'reminders',
                    ),
                  ),
                  GoRoute(
                    path: 'notifications',
                    builder: (_, _) => const NotificationsScreen(),
                  ),
                  GoRoute(
                    path: 'reports',
                    builder: (_, _) => const ReportsScreen(),
                  ),
                  GoRoute(
                    path: 'admin',
                    builder: (_, _) => const AdminAnalyticsScreen(),
                    routes: [
                      GoRoute(
                        path: 'users',
                        builder: (_, _) => const UserManagementScreen(),
                      ),
                    ],
                  ),
                  GoRoute(
                    path: 'settings',
                    builder: (_, _) => const SettingsScreen(),
                  ),
                ],
              ),
            ],
          ),
        ],
      ),
    ],
  );
});
