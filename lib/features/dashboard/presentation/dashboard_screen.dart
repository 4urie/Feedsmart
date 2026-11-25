import '../../../core/supabase_config.dart';
import '../../sensors/presentation/water_tank_card.dart';
import 'package:feedsmart/shared/widgets/farm_art.dart';
import '../../feeding/presentation/feeder_control_card.dart';
import '../../feeding/presentation/bulk_feeding_card.dart';
import '../../feeding/domain/feeder_target.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../../features/auth/domain/user_role.dart';
import '../../../features/auth/domain/user_permission.dart';
import '../../../app/app_theme.dart';
import '../../../features/auth/presentation/auth_providers.dart';
import '../../../features/cages/data/cages_repository.dart';
import '../../../features/health/data/health_repository.dart';
import '../../../features/health/data/health_guide_seed.dart';
import '../../../features/iot/iot_providers.dart';
import '../../../features/pigs/data/pigs_repository.dart';
import '../../../models/alert_item.dart';
import '../../../models/sensor_reading.dart';
import '../../../shared/widgets/kpi_card.dart';
import '../../../shared/widgets/section_header.dart';
import 'dashboard_health_reminders.dart';
import '../../notifications/data/alerts_repository.dart';

class DashboardScreen extends ConsumerWidget {
  const DashboardScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final user = ref.watch(currentUserProvider);
    final theme = Theme.of(context);
    final cs = theme.colorScheme;

    final greeting = _greeting();

    return Scaffold(
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '$greeting, ${user?.username ?? 'Farmer'}!',
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            Text(
              'SwineSense Dashboard',
              style: theme.textTheme.labelSmall?.copyWith(
                color: cs.onSurfaceVariant,
              ),
            ),
          ],
        ),
        actions: [
          if (user != null)
            Padding(
              padding: const EdgeInsets.only(right: 12),
              child: Chip(
                label: Text(user.role.label),
                avatar: Icon(
                  user.role.storageKey == 'admin'
                      ? Icons.admin_panel_settings_outlined
                      : Icons.person_outline,
                  size: 16,
                ),
                backgroundColor: cs.primaryContainer,
                labelStyle: TextStyle(
                  color: cs.onPrimaryContainer,
                  fontWeight: FontWeight.w600,
                  fontSize: 12,
                ),
                padding: EdgeInsets.zero,
              ),
            ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: () async =>
            await Future.delayed(const Duration(milliseconds: 400)),
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            _DashboardHero(name: user?.username ?? 'Farmer'),
            const SizedBox(height: 20),
            const SectionHeader(title: 'Farm overview'),
            Consumer(
              builder: (context, ref, child) {
                final pigCount = ref.watch(
                  pigsNotifierProvider.select(
                    (pigs) => pigs.where((p) => !p.isArchived).length,
                  ),
                );
                final activeCages = ref.watch(activeCagesCountProvider);
                final waterLevel = ref
                    .watch(sharedWaterLevelProvider)
                    .valueOrNull;
                final waterDemo = ref.watch(sharedWaterDemoModeProvider);
                return _KpiRow(
                  pigCount: pigCount,
                  activeCages: activeCages,
                  feederTotal: FeederTarget.all.length,
                  waterLevel: waterLevel,
                  waterDemo: waterDemo,
                  waterMessage: waterLevel == null
                      ? ref.watch(sharedWaterMessageProvider).title
                      : '',
                );
              },
            ),
            const SizedBox(height: 20),
            const SectionHeader(title: 'Quick access'),
            _QuickAccess(
              canManagePigs: user?.can(UserPermission.managePigs) ?? false,
              canManageCages: user?.can(UserPermission.manageCages) ?? false,
              canManageFeeding:
                  user?.can(UserPermission.manageFeeding) ?? false,
              canViewReports: user?.can(UserPermission.viewReports) ?? false,
            ),
            const SizedBox(height: 20),
            const BulkFeedingCard(),
            const SizedBox(height: 8),
            const SectionHeader(title: 'Connected devices'),
            const FeederConnectionsCard(),
            const SizedBox(height: 14),
            Consumer(
              builder: (context, ref, child) {
                final waterState = ref.watch(sharedWaterLevelProvider);
                final waterLevel = waterState.valueOrNull;
                final waterDemo = ref.watch(sharedWaterDemoModeProvider);
                return WaterTankCard(
                  level: waterLevel,
                  demo: waterDemo,
                  loading: waterState.isLoading,
                  message: waterLevel == null
                      ? ref.watch(sharedWaterMessageProvider)
                      : SharedWaterMessage.noReading,
                );
              },
            ),
            const SizedBox(height: 14),

            SectionHeader(
              title: 'Live Sensors',
              trailing: TextButton.icon(
                icon: const Icon(Icons.sensors, size: 16),
                label: const Text('View All'),
                onPressed: () => context.go('/app/sensors'),
              ),
            ),
            Consumer(
              builder: (context, ref, child) {
                final sensor = ref.watch(sensorReadingProvider);
                final temperature = ref.watch(
                  farmTemperatureProvider.select(
                    (v) => v.valueOrNull?.ambientC,
                  ),
                );
                final weight = ref.watch(
                  feedCurrentProvider.select((v) => v.valueOrNull?.weightKg),
                );
                return sensor.when(
                  loading: () =>
                      const Center(child: CircularProgressIndicator()),
                  error: (e, _) => Text('Sensor error: $e'),
                  data: (reading) {
                    final ambientTemp =
                        temperature ??
                        (SupabaseConfig.isConfigured
                            ? null
                            : reading.temperature);
                    return _SensorGrid(
                      reading: reading,
                      ambientTemp: ambientTemp,
                      coolingNeeded: ambientTemp != null && ambientTemp >= 34,
                      critical: ambientTemp != null && ambientTemp >= 38,
                      warm:
                          ambientTemp != null &&
                          ambientTemp >= 30 &&
                          ambientTemp < 34,
                      feedLevelOverride: weight == null
                          ? null
                          : (weight / feeder1FeedCapacityKg * 100)
                                .clamp(0, 100)
                                .toDouble(),
                    );
                  },
                );
              },
            ),
            const SizedBox(height: 14),

            // ── Recent alerts ────────────────────────────────────
            SectionHeader(
              title: 'Active Alerts',
              trailing: TextButton.icon(
                icon: const Icon(Icons.notifications_outlined, size: 16),
                label: const Text('See All'),
                onPressed: () => context.go('/app/more/notifications'),
              ),
            ),
            Consumer(
              builder: (context, ref, child) {
                final demo = ref.watch(alertsDemoModeProvider);
                final data = ref.watch(alertsProvider);
                final alerts = demo
                    ? ref.watch(mockIotServiceProvider).alerts
                    : (data.valueOrNull ?? const <AlertItem>[])
                          .where((a) => a.needsAttention)
                          .toList();
                return Column(
                  children: [
                    if (demo) const Text('Demo alerts — example data'),
                    if (!demo && data.hasError)
                      const Text(
                        'Live alerts unavailable. Check the connection and alert setup.',
                      ),
                    if (!demo && data.isLoading)
                      const LinearProgressIndicator(),
                    if (!demo &&
                        !data.isLoading &&
                        !data.hasError &&
                        alerts.isEmpty)
                      const Text('No unacknowledged alerts.'),
                    ...alerts.take(3).map((a) => _AlertTile(alert: a)),
                  ],
                );
              },
            ),

            // ── Health reminders ────────────────────────────────
            if (user?.can(UserPermission.viewHealthGuide) ?? false)
              Card(
                child: ListTile(
                  leading: const Icon(Icons.event_available),
                  title: const Text('Farm Reminders'),
                  subtitle: const Text('Today, upcoming care and feeding'),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => context.push('/app/more/reminders'),
                ),
              ),
            if (user?.can(UserPermission.viewHealthGuide) ?? false)
              Consumer(
                builder: (context, ref, child) {
                  final healthReminders = ref.watch(
                    healthRemindersNotifierProvider,
                  );
                  if (healthReminders.isEmpty) return const SizedBox.shrink();
                  return Column(
                    children: [
                      const SizedBox(height: 14),
                      SectionHeader(
                        title: 'Health Reminders',
                        trailing: TextButton.icon(
                          icon: const Icon(Icons.open_in_new, size: 16),
                          label: const Text('Open Guide'),
                          onPressed: () => context.go('/app/more/health'),
                        ),
                      ),
                      DashboardHealthReminders(
                        reminders: healthReminders,
                        pigs: ref.watch(pigsNotifierProvider),
                        cages: ref.watch(cagesNotifierProvider),
                        catalog:
                            ref.watch(healthGuideCatalogProvider).value ??
                            seedHealthGuideCatalog,
                        onOpenGuide: () => context.go('/app/more/health'),
                      ),
                    ],
                  );
                },
              ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
  }

  String _greeting() {
    final h = DateTime.now().hour;
    if (h < 12) return 'Good morning';
    if (h < 17) return 'Good afternoon';
    return 'Good evening';
  }
}

class _DashboardHero extends StatelessWidget {
  const _DashboardHero({required this.name});
  final String name;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(20, 18, 12, 18),
      decoration: BoxDecoration(
        gradient: SwineTokens.greenGradient,
        borderRadius: BorderRadius.circular(24),
        boxShadow: const [SwineTokens.shadow],
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'YOUR FARM AT A GLANCE',
                  style: Theme.of(context).textTheme.labelSmall?.copyWith(
                    color: Colors.white70,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 1.2,
                  ),
                ),
                const SizedBox(height: 7),
                Text(
                  'Welcome, $name',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.titleLarge?.copyWith(
                    color: Colors.white,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 5),
                Text(
                  'Stay connected to your farm.',
                  style: Theme.of(
                    context,
                  ).textTheme.bodySmall?.copyWith(color: Colors.white),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          ClipRRect(
            borderRadius: BorderRadius.circular(18),
            child: const FarmArt(
              FarmAsset.appIcon,
              width: 94,
              height: 94,
              semanticLabel: 'SwineSense mascot',
            ),
          ),
        ],
      ),
    );
  }
}

class _QuickAccess extends StatelessWidget {
  const _QuickAccess({
    required this.canManagePigs,
    required this.canManageCages,
    required this.canManageFeeding,
    required this.canViewReports,
  });
  final bool canManagePigs, canManageCages, canManageFeeding, canViewReports;

  @override
  Widget build(BuildContext context) {
    final items = <(String, FarmAsset, String)>[
      if (canManagePigs) ('Swine', FarmAsset.pig, '/app/pigs'),
      if (canManageCages) ('Pens', FarmAsset.cage, '/app/cages'),
      if (canManageFeeding)
        ('Feeding', FarmAsset.schedule, '/app/more/feeding'),
      ('Water', FarmAsset.water, '/app/sensors/water'),
      ('Temperature', FarmAsset.temperature, '/app/sensors/temperature'),
      if (canViewReports) ('Reports', FarmAsset.reports, '/app/more/reports'),
    ];
    return LayoutBuilder(
      builder: (context, constraints) {
        final columns = constraints.maxWidth >= 600 ? 6 : 3;
        return GridView.builder(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: columns,
            mainAxisSpacing: 8,
            crossAxisSpacing: 8,
            childAspectRatio: 0.91,
          ),
          itemCount: items.length,
          itemBuilder: (context, index) {
            final (label, asset, route) = items[index];
            return Card(
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                onTap: () => context.go(route),
                child: Padding(
                  padding: const EdgeInsets.all(8),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Flexible(child: FarmArt(asset, width: 62, height: 62)),
                      const SizedBox(height: 5),
                      Text(
                        label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        textAlign: TextAlign.center,
                        style: Theme.of(context).textTheme.labelMedium
                            ?.copyWith(fontWeight: FontWeight.w700),
                      ),
                    ],
                  ),
                ),
              ),
            );
          },
        );
      },
    );
  }
}

// ── KPI Row ─────────────────────────────────────────────────────────────────

class _KpiRow extends StatelessWidget {
  final int pigCount;
  final int activeCages;
  final int feederTotal;
  final double? waterLevel;
  final bool waterDemo;
  final String waterMessage;

  const _KpiRow({
    required this.pigCount,
    required this.activeCages,
    required this.feederTotal,
    required this.waterLevel,
    required this.waterDemo,
    required this.waterMessage,
  });

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final isWide = constraints.maxWidth >= 640;

        return GridView.count(
          crossAxisCount: isWide ? 4 : 2,
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          mainAxisSpacing: 10,
          crossAxisSpacing: 10,
          childAspectRatio: isWide ? 1.35 : 1.22,
          children: [
            KpiCard(
              label: 'Total Pigs',
              value: '$pigCount',
              icon: Icons.pets,
              color: Colors.green.shade700,
              onTap: () => GoRouter.of(context).go('/app/pigs'),
            ),
            KpiCard(
              label: 'Active Cages',
              value: '$activeCages',
              icon: Icons.grid_view_rounded,
              color: Colors.teal.shade600,
              onTap: () => GoRouter.of(context).go('/app/cages'),
            ),
            KpiCard(
              label: 'Feeder Total',
              value: '$feederTotal',
              icon: Icons.agriculture_outlined,
              color: Colors.green.shade600,
              onTap: () => GoRouter.of(context).go('/app/cages'),
            ),
            KpiCard(
              label: waterDemo ? 'Shared Water (Demo)' : 'Shared Water',
              value: waterLevel == null
                  ? waterMessage
                  : '${waterLevel!.toStringAsFixed(0)}%',
              icon: Icons.water_drop_outlined,
              color: waterLevel == null
                  ? Colors.grey
                  : waterLevel! < 25
                  ? Colors.red.shade600
                  : Colors.blue.shade600,
              onTap: () => GoRouter.of(context).go('/app/sensors/water'),
            ),
          ],
        );
      },
    );
  }
}

// Live sensor grid.

class _SensorGrid extends StatelessWidget {
  final SensorReading reading;
  final double? ambientTemp;
  final bool coolingNeeded;
  final bool critical;
  final bool warm;
  final double? feedLevelOverride;
  const _SensorGrid({
    required this.reading,
    required this.ambientTemp,
    required this.coolingNeeded,
    required this.critical,
    required this.warm,
    required this.feedLevelOverride,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    Widget tile(
      String label,
      String value,
      IconData icon,
      Color color, {
      String? sub,
      VoidCallback? onTap,
    }) {
      return GestureDetector(
        onTap: onTap,
        child: Card(
          elevation: 2,
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(7),
                      decoration: BoxDecoration(
                        color: color.withValues(alpha: 0.15),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Icon(icon, color: color, size: 18),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        label,
                        style: theme.textTheme.labelMedium?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                ),
                const Spacer(),
                FittedBox(
                  alignment: Alignment.centerLeft,
                  fit: BoxFit.scaleDown,
                  child: Text(
                    value,
                    style: theme.textTheme.headlineSmall?.copyWith(
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                if (sub != null)
                  Text(
                    sub,
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
              ],
            ),
          ),
        ),
      );
    }

    final feedLevel = feedLevelOverride ?? reading.feedLevel;
    return GridView.count(
      crossAxisCount: 2,
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      mainAxisSpacing: 10,
      crossAxisSpacing: 10,
      childAspectRatio: 1.1,
      children: [
        tile(
          'Temperature',
          ambientTemp == null
              ? 'Unavailable'
              : '${ambientTemp!.toStringAsFixed(1)}°C',
          Icons.thermostat,
          critical
              ? Colors.red.shade700
              : coolingNeeded
              ? Colors.red.shade600
              : warm
              ? Colors.orange.shade700
              : Colors.green.shade600,
          sub: ambientTemp == null
              ? 'ESP32 #3'
              : critical
              ? 'Critical'
              : coolingNeeded
              ? 'Cooling recommended'
              : warm
              ? 'Warm'
              : 'Normal',
          onTap: () => GoRouter.of(context).go('/app/sensors/temperature'),
        ),
        tile(
          'Feeder 1',
          '${feedLevel.toStringAsFixed(0)}% ',
          Icons.grass_rounded,
          feedLevel < 10
              ? Colors.red.shade600
              : feedLevel < 25
              ? Colors.orange.shade700
              : Colors.green.shade600,
          sub: feedLevel < 10
              ? 'Critical'
              : feedLevel < 25
              ? 'Low'
              : 'Normal',
          onTap: () => GoRouter.of(context).go('/app/sensors/feed'),
        ),
      ],
    );
  }
}

// ── Alert tile ───────────────────────────────────────────────────────────────

class _AlertTile extends StatelessWidget {
  final AlertItem alert;
  const _AlertTile({required this.alert});

  Color _severityColor() {
    switch (alert.severity) {
      case AlertSeverity.critical:
        return Colors.red.shade600;
      case AlertSeverity.warning:
        return Colors.orange.shade700;
      case AlertSeverity.info:
        return Colors.blue.shade600;
    }
  }

  IconData _typeIcon() {
    switch (alert.type) {
      case AlertType.feedLow:
        return Icons.grass;
      case AlertType.waterLow:
        return Icons.water_drop;
      case AlertType.highTemperature:
        return Icons.thermostat;
      case AlertType.airQualityBad:
        return Icons.air;
      case AlertType.powerFallback:
        return Icons.power_off;
      case AlertType.feedingMissed:
      case AlertType.offlineAutonomous:
        return Icons.warning_amber_rounded;
    }
  }

  String _timeAgo() {
    final diff = DateTime.now().difference(alert.timestamp);
    if (diff.inMinutes < 60) return '${diff.inMinutes}m ago';
    if (diff.inHours < 24) return '${diff.inHours}h ago';
    return '${diff.inDays}d ago';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color = _severityColor();
    return Card(
      elevation: 0,
      color: color.withValues(alpha: 0.08),
      margin: const EdgeInsets.only(bottom: 8),
      child: ListTile(
        leading: Container(
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(
            color: color.withValues(alpha: 0.15),
            shape: BoxShape.circle,
          ),
          child: Icon(_typeIcon(), color: color, size: 20),
        ),
        title: Text(
          alert.message,
          style: theme.textTheme.bodyMedium?.copyWith(
            fontWeight: FontWeight.w600,
          ),
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
        ),
        trailing: Text(
          _timeAgo(),
          style: theme.textTheme.labelSmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
        dense: true,
      ),
    );
  }
}
