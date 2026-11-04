import 'package:feedsmart/shared/widgets/farm_art.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../features/auth/domain/user_permission.dart';
import '../../features/auth/presentation/auth_providers.dart';

class MoreScreen extends ConsumerWidget {
  const MoreScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final user = ref.watch(currentUserProvider);
    final canViewAdminAnalytics =
        user?.can(UserPermission.viewAdminAnalytics) ?? false;
    final canManageUsers = user?.can(UserPermission.manageUsers) ?? false;
    final canManageFeeding = user?.can(UserPermission.manageFeeding) ?? false;
    final canViewReports = user?.can(UserPermission.viewReports) ?? false;
    final canViewHealthGuide =
        user?.can(UserPermission.viewHealthGuide) ?? false;

    final items = [
      if (canViewHealthGuide)
        _MoreItem(
          icon: Icons.event_available,
          color: Colors.green.shade700,
          label: 'Farm Reminders',
          subtitle: 'Today, upcoming tasks & care schedules',
          path: '/app/more/reminders',
        ),
      if (canManageFeeding)
        _MoreItem(
          icon: Icons.bar_chart_rounded,
          color: Colors.green.shade600,
          label: 'Feed Analytics',
          subtitle: 'Charts, schedules & logs',
          path: '/app/more/feeding',
        ),
      _MoreItem(
        icon: Icons.notifications_outlined,
        color: Colors.orange.shade700,
        label: 'Notifications',
        subtitle: 'Alerts & warnings',
        path: '/app/more/notifications',
      ),
      if (canViewHealthGuide)
        _MoreItem(
          icon: Icons.health_and_safety_outlined,
          color: Colors.cyan.shade700,
          label: 'Health Guide',
          subtitle: 'Pig health guide & reminders',
          path: '/app/more/health',
        ),
      if (canViewReports)
        _MoreItem(
          icon: Icons.history,
          color: Colors.indigo.shade500,
          label: 'Reports & History',
          subtitle: 'Feeding, sensor & activity logs',
          path: '/app/more/reports',
        ),
      if (canViewAdminAnalytics)
        _MoreItem(
          icon: Icons.admin_panel_settings_outlined,
          color: Colors.deepPurple.shade600,
          label: 'Admin Analytics',
          subtitle: 'Advanced farm analytics',
          path: '/app/more/admin',
        ),
      if (canManageUsers)
        _MoreItem(
          icon: Icons.manage_accounts_outlined,
          color: Colors.blueGrey.shade700,
          label: 'User Management',
          subtitle: 'Caretaker accounts',
          path: '/app/more/admin/users',
        ),
      _MoreItem(
        icon: Icons.settings_outlined,
        color: Colors.grey.shade700,
        label: 'Settings & Profile',
        subtitle: 'Theme, API & account',
        path: '/app/more/settings',
      ),
    ];

    return Scaffold(
      appBar: AppBar(title: const Text('More')),
      body: ListView.separated(
        padding: const EdgeInsets.all(16),
        itemCount: items.length,
        separatorBuilder: (_, _) => const SizedBox(height: 10),
        itemBuilder: (_, i) => _MoreTile(item: items[i]),
      ),
    );
  }
}

class _MoreItem {
  final IconData icon;
  final Color color;
  final String label;
  final String subtitle;
  final String path;

  const _MoreItem({
    required this.icon,
    required this.color,
    required this.label,
    required this.subtitle,
    required this.path,
  });
}

class _MoreTile extends StatelessWidget {
  final _MoreItem item;
  const _MoreTile({required this.item});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      elevation: 2,
      child: InkWell(
        onTap: () => context.push(item.path),
        borderRadius: BorderRadius.circular(16),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Row(
            children: [
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: item.color.withValues(alpha: 0.13),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: FarmCategoryIcon(item.icon, color: item.color, size: 36),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      item.label,
                      style: theme.textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    Text(
                      item.subtitle,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              Icon(
                Icons.arrow_forward_ios,
                size: 14,
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
