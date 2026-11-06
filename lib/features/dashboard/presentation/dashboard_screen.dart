import '../../sensors/presentation/water_tank_card.dart';
import 'package:feedsmart/shared/widgets/farm_art.dart';
import '../../feeding/presentation/feeder_control_card.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../../features/auth/domain/user_role.dart';
import '../../../features/auth/domain/user_permission.dart';
import '../../../app/app_theme.dart';
import '../../../features/auth/presentation/auth_providers.dart';
import '../../../features/cages/data/cages_repository.dart';
import '../../../features/health/data/health_repository.dart';
import '../../../features/health/domain/health_reminder.dart';
import '../../../features/iot/iot_providers.dart';
import '../../../features/pigs/data/pigs_repository.dart';
import '../../../models/alert_item.dart';
import '../../../models/analysis_result.dart';
import '../../../models/power_status.dart';
import '../../../models/sensor_reading.dart';
import '../../../shared/widgets/kpi_card.dart';
import '../../../shared/widgets/section_header.dart';
import '../../../shared/widgets/status_badge.dart';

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
                final weight = ref.watch(
                  feedCurrentProvider.select((v) => v.valueOrNull?.weightKg),
                );
                final feedLevel = weight == null
                    ? ref.watch(
                        sensorReadingProvider.select(
                          (v) => v.valueOrNull?.feedLevel,
                        ),
                      )
                    : (weight / 50 * 100).clamp(0, 100).toDouble();
                if (feedLevel == null) {
                  final sensor = ref.watch(sensorReadingProvider);
                  if (sensor.hasError) {
                    return Text('Sensor error: ${sensor.error}');
                  }
                  return const Center(child: CircularProgressIndicator());
                }
                return _KpiRow(
                  pigCount: pigCount,
                  activeCages: activeCages,
                  feedLevel: feedLevel,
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

            // ── Power status banner ──────────────────────────────
            Consumer(
              builder: (context, ref, child) {
                final powerAsync = ref.watch(powerStatusProvider);
                final connectionAsync = ref.watch(
                  deviceConnectionStatusProvider,
                );
                return powerAsync.when(
                  loading: () => const SizedBox.shrink(),
                  error: (_, _) => const SizedBox.shrink(),
                  data: (power) => _FeederStatusCard(
                    power: power,
                    connection: connectionAsync.value,
                  ),
                );
              },
            ),
            const SizedBox(height: 14),

            // ── Condition analysis banner ────────────────────────
            Consumer(
              builder: (context, ref, child) {
                final sensor = ref.watch(sensorReadingProvider);
                final waterLevel = ref
                    .watch(sharedWaterLevelProvider)
                    .valueOrNull;
                final ambientTemp = ref.watch(
                  farmTemperatureProvider.select(
                    (v) => v.valueOrNull?.ambientC,
                  ),
                );
                return sensor.when(
                  loading: () => const SizedBox.shrink(),
                  error: (e, _) => Text('Sensor error: $e'),
                  data: (reading) => _ConditionBanner(
                    analysis: AnalysisResult.analyze(
                      SensorReading(
                        feedLevel: reading.feedLevel,
                        waterLevel: waterLevel ?? reading.waterLevel,
                        temperature: ambientTemp ?? reading.temperature,
                        objectTemperature: reading.objectTemperature,
                        airQualityPpm: 0,
                        timestamp: reading.timestamp,
                      ),
                      includeWater: waterLevel != null,
                    ),
                  ),
                );
              },
            ),
            const SizedBox(height: 14),

            // ── Sensor grid ──────────────────────────────────────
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
                    final ambientTemp = temperature ?? reading.temperature;
                    return _SensorGrid(
                      reading: reading,
                      ambientTemp: ambientTemp,
                      coolingNeeded: ambientTemp >= 34,
                      critical: ambientTemp >= 38,
                      warm: ambientTemp >= 30 && ambientTemp < 34,
                      feedLevelOverride: weight == null
                          ? null
                          : (weight / 50 * 100).clamp(0, 100).toDouble(),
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
                final service = ref.watch(mockIotServiceProvider);
                final supabaseAlertsAsync = ref.watch(alertsProvider);
                final connectionAsync = ref.watch(
                  deviceConnectionStatusProvider,
                );
                return Column(
                  children: _activeAlerts(
                    mockAlerts: service.alerts
                        .where((a) => a.type != AlertType.waterLow)
                        .toList(),
                    supabaseAlerts: supabaseAlertsAsync.value ?? const [],
                    connection: connectionAsync.value,
                  ).take(3).map((a) => _AlertTile(alert: a)).toList(),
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
                    _HealthRemindersCard(reminders: healthReminders),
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

List<AlertItem> _activeAlerts({
  required List<AlertItem> mockAlerts,
  required List<AlertItem> supabaseAlerts,
  required DeviceConnectionStatus? connection,
}) {
  final alerts = <AlertItem>[...supabaseAlerts, ...mockAlerts];

  if (connection != null &&
      connection.hasLiveSource &&
      !connection.isOnline &&
      !alerts.any((alert) => alert.type == AlertType.offlineAutonomous)) {
    alerts.insert(
      0,
      AlertItem(
        type: AlertType.offlineAutonomous,
        message: connection.offlineMessage,
        severity: AlertSeverity.warning,
        timestamp: DateTime.now(),
      ),
    );
  }

  alerts.sort((a, b) => b.timestamp.compareTo(a.timestamp));
  return alerts;
}

// ── KPI Row ─────────────────────────────────────────────────────────────────

class _KpiRow extends StatelessWidget {
  final int pigCount;
  final int activeCages;
  final double feedLevel;
  final double? waterLevel;
  final bool waterDemo;
  final String waterMessage;

  const _KpiRow({
    required this.pigCount,
    required this.activeCages,
    required this.feedLevel,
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
              label: 'Feed Level',
              value: '${feedLevel.toStringAsFixed(0)}%',
              icon: Icons.grass_rounded,
              color: feedLevel < 25
                  ? Colors.red.shade600
                  : Colors.green.shade600,
              onTap: () => GoRouter.of(context).go('/app/sensors/feed'),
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

// ── Feeder status card ───────────────────────────────────────────────────────

class _FeederStatusCard extends StatelessWidget {
  final PowerStatus power;
  final DeviceConnectionStatus? connection;

  const _FeederStatusCard({required this.power, required this.connection});

  IconData _powerIcon() {
    switch (power.source) {
      case PowerSource.battery:
        return Icons.battery_charging_full;
      case PowerSource.grid:
        return Icons.power_outlined;
    }
  }

  Color _powerColor() {
    switch (power.source) {
      case PowerSource.battery:
        return Colors.green.shade600;
      case PowerSource.grid:
        return Colors.deepOrange.shade600;
    }
  }

  String _powerLabel() {
    switch (power.source) {
      case PowerSource.battery:
        return 'Battery power';
      case PowerSource.grid:
        return 'Grid power';
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final statusOnline = connection?.hasLiveSource == true
        ? connection!.isOnline
        : power.online;
    final statusLabel = statusOnline ? 'Online' : 'Offline / Autonomous';
    final statusLevel = statusOnline ? StatusLevel.ok : StatusLevel.warning;
    final feederName = connection?.deviceName ?? 'FeedSmart Feeder 1';
    final lastSeenLabel = connection?.lastSeenLabel ?? 'No device update yet';
    final powerColor = _powerColor();
    final headline = statusOnline
        ? '$feederName is online'
        : '$feederName is offline';

    return Card(
      elevation: 0,
      color: cs.surfaceContainerHighest,
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Text(
                  'Feeder Status',
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const Spacer(),
                StatusBadge(label: statusLabel, level: statusLevel),
              ],
            ),
            const SizedBox(height: 12),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: 42,
                  height: 42,
                  decoration: BoxDecoration(
                    color: statusLevel.color(context).withValues(alpha: 0.15),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Icon(
                    statusOnline
                        ? Icons.check_circle_outline
                        : Icons.warning_amber_rounded,
                    color: statusLevel.color(context),
                    size: 24,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        headline,
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        lastSeenLabel,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: statusOnline
                              ? cs.onSurfaceVariant
                              : Colors.orange.shade800,
                          fontWeight: statusOnline
                              ? FontWeight.w500
                              : FontWeight.w700,
                        ),
                      ),
                      if (!statusOnline) ...[
                        const SizedBox(height: 4),
                        Text(
                          connection?.offlineMessage ??
                              'Feeding will continue using saved local schedule.',
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: cs.onSurfaceVariant,
                          ),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                _FeederMetaChip(
                  icon: Icons.wifi,
                  label:
                      connection?.wifiSignalLabel ?? 'WiFi signal unavailable',
                ),
                _FeederMetaChip(
                  icon: _powerIcon(),
                  label: '${_powerLabel()} - ${power.batteryPercent}%',
                  color: powerColor,
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _FeederMetaChip extends StatelessWidget {
  final IconData icon;
  final String label;
  final Color? color;

  const _FeederMetaChip({required this.icon, required this.label, this.color});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final chipColor = color ?? cs.primary;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
      decoration: BoxDecoration(
        color: chipColor.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, color: chipColor, size: 15),
          const SizedBox(width: 6),
          Flexible(
            child: Text(
              label,
              style: theme.textTheme.labelSmall?.copyWith(
                color: cs.onSurface,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// ── Condition banner ─────────────────────────────────────────────────────────

class _ConditionBanner extends StatelessWidget {
  final AnalysisResult analysis;
  const _ConditionBanner({required this.analysis});

  Color _color() {
    switch (analysis.condition) {
      case PenCondition.normal:
        return Colors.green.shade600;
      case PenCondition.warning:
        return Colors.orange.shade700;
      case PenCondition.depleted:
        return Colors.red.shade600;
    }
  }

  IconData _icon() {
    switch (analysis.condition) {
      case PenCondition.normal:
        return Icons.check_circle_outline;
      case PenCondition.warning:
        return Icons.warning_amber_rounded;
      case PenCondition.depleted:
        return Icons.error_outline;
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color = _color();
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: color.withValues(alpha: 0.30)),
      ),
      child: Row(
        children: [
          Icon(_icon(), color: color),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              analysis.reasons.join('  •  '),
              style: theme.textTheme.bodySmall?.copyWith(
                color: color,
                fontWeight: FontWeight.w600,
              ),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
    );
  }
}

// ── Sensor grid ──────────────────────────────────────────────────────────────

class _SensorGrid extends StatelessWidget {
  final SensorReading reading;
  final double ambientTemp;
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
          '${ambientTemp.toStringAsFixed(1)}°C',
          Icons.thermostat,
          critical
              ? Colors.red.shade700
              : coolingNeeded
              ? Colors.red.shade600
              : warm
              ? Colors.orange.shade700
              : Colors.green.shade600,
          sub: critical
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

// ── Health reminders card ─────────────────────────────────────────────────────

class _HealthRemindersCard extends StatelessWidget {
  final List<HealthReminder> reminders;
  const _HealthRemindersCard({required this.reminders});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    int count(HealthReminderDisplayStatus display) =>
        reminders.where((r) => r.displayStatus == display).length;

    Widget row(IconData icon, Color color, String label, int value) {
      return Row(
        children: [
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.15),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(icon, color: color, size: 20),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              label,
              style: theme.textTheme.bodyMedium?.copyWith(
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          Text(
            '$value',
            style: theme.textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.w800,
              color: color,
            ),
          ),
        ],
      );
    }

    return GestureDetector(
      onTap: () => GoRouter.of(context).go('/app/more/health'),
      child: Card(
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            children: [
              row(
                Icons.warning_amber_rounded,
                Colors.orange.shade700,
                'Due Today',
                count(HealthReminderDisplayStatus.due),
              ),
              const SizedBox(height: 10),
              row(
                Icons.event_available,
                Colors.blue.shade600,
                'Upcoming',
                count(HealthReminderDisplayStatus.upcoming),
              ),
              const SizedBox(height: 10),
              row(
                Icons.check_circle_outline,
                Colors.green.shade600,
                'Completed',
                count(HealthReminderDisplayStatus.completed),
              ),
            ],
          ),
        ),
      ),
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
