import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../../features/auth/domain/user_role.dart';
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
    final sensorAsync = ref.watch(sensorReadingProvider);
    final farmTempAsync = ref.watch(farmTemperatureProvider);
    final feedCurrentAsync = ref.watch(feedCurrentProvider);
    final airCurrentAsync = ref.watch(airQualityCurrentProvider);
    final powerAsync = ref.watch(powerStatusProvider);
    final connectionAsync = ref.watch(deviceConnectionStatusProvider);
    final supabaseAlertsAsync = ref.watch(alertsProvider);
    final pigs = ref.watch(pigsNotifierProvider);
    final activeCages = ref.watch(activeCagesCountProvider);
    final healthReminders = ref.watch(healthRemindersNotifierProvider);
    final service = ref.watch(mockIotServiceProvider);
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
              'FeedSmart Dashboard',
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
        child: sensorAsync.when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (e, _) => Center(child: Text('Sensor error: $e')),
          data: (reading) {
            final feedWeightKg = feedCurrentAsync.value?.weightKg;
            final feedCapacityKg = 50.0;
            final feedLevelFromWeight = feedWeightKg == null
                ? null
                : ((feedWeightKg / feedCapacityKg) * 100)
                      .clamp(0, 100)
                      .toDouble();
            final feedLevel = feedLevelFromWeight ?? reading.feedLevel;
            final ambientTemp =
                farmTempAsync.value?.ambientC ?? reading.temperature;
            final airQualityValue = airCurrentAsync.value?.value;
            final critical = ambientTemp >= 38;
            final coolingNeeded = ambientTemp >= 34;
            final warm = ambientTemp >= 30 && ambientTemp < 34;
            final analysis = AnalysisResult.analyze(
              SensorReading(
                feedLevel: reading.feedLevel,
                waterLevel: reading.waterLevel,
                temperature: ambientTemp,
                objectTemperature: reading.objectTemperature,
                humidity: reading.humidity,
                airQualityPpm: airQualityValue ?? 0,
                timestamp: reading.timestamp,
              ),
            );
            return ListView(
              padding: const EdgeInsets.all(16),
              children: [
                // ── KPI Summary Row ──────────────────────────────────
                _KpiRow(
                  pigCount: pigs.length,
                  activeCages: activeCages,
                  feedLevel: feedLevel,
                  waterLevel: reading.waterLevel,
                ),
                const SizedBox(height: 14),

                // ── Power status banner ──────────────────────────────
                powerAsync.when(
                  loading: () => const SizedBox.shrink(),
                  error: (_, _) => const SizedBox.shrink(),
                  data: (power) => _PowerBanner(
                    power: power,
                    connection: connectionAsync.value,
                  ),
                ),
                const SizedBox(height: 14),

                // ── Condition analysis banner ────────────────────────
                _ConditionBanner(analysis: analysis),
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
                _SensorGrid(
                  reading: reading,
                  ambientTemp: ambientTemp,
                  coolingNeeded: coolingNeeded,
                  critical: critical,
                  warm: warm,
                  feedLevelOverride: feedLevelFromWeight,
                  airQualityValue: airQualityValue,
                ),
                const SizedBox(height: 14),

                // ── Daily feed chart ─────────────────────────────────
                SectionHeader(
                  title: 'Feed Consumption (7 Days)',
                  trailing: TextButton.icon(
                    icon: const Icon(Icons.bar_chart, size: 16),
                    label: const Text('Analytics'),
                    onPressed: () => context.go('/app/more/feeding'),
                  ),
                ),
                _DailyFeedChart(history: service.penConsumptionHistory),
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
                ..._activeAlerts(
                  mockAlerts: service.alerts,
                  supabaseAlerts: supabaseAlertsAsync.value ?? const [],
                  connection: connectionAsync.value,
                ).take(3).map((a) => _AlertTile(alert: a)),

                // ── Health reminders ────────────────────────────────
                if (healthReminders.isNotEmpty) ...[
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
                const SizedBox(height: 8),
              ],
            );
          },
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
  final double waterLevel;

  const _KpiRow({
    required this.pigCount,
    required this.activeCages,
    required this.feedLevel,
    required this.waterLevel,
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
              label: 'Water Level',
              value: '${waterLevel.toStringAsFixed(0)}%',
              icon: Icons.water_drop_outlined,
              color: waterLevel < 25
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

// ── Power banner ─────────────────────────────────────────────────────────────

class _PowerBanner extends StatelessWidget {
  final PowerStatus power;
  final DeviceConnectionStatus? connection;

  const _PowerBanner({required this.power, required this.connection});

  IconData _icon() {
    switch (power.source) {
      case PowerSource.solar:
        return Icons.wb_sunny_outlined;
      case PowerSource.battery:
        return Icons.battery_charging_full;
      case PowerSource.grid:
        return Icons.power_outlined;
    }
  }

  Color _color() {
    switch (power.source) {
      case PowerSource.solar:
        return Colors.amber.shade700;
      case PowerSource.battery:
        return Colors.green.shade600;
      case PowerSource.grid:
        return Colors.deepOrange.shade600;
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final color = _color();
    final statusOnline = connection?.hasLiveSource == true
        ? connection!.isOnline
        : power.online;
    final statusLabel = statusOnline ? 'Online' : 'Offline';
    final statusLevel = statusOnline ? StatusLevel.ok : StatusLevel.warning;
    final detail = statusOnline
        ? (connection?.hasLiveSource == true
                  ? connection!.lastSeenLabel
                  : null) ??
              'Solar ${power.solarWatts.toStringAsFixed(0)} W output'
        : 'Offline / Autonomous Mode. ${connection?.lastSeenLabel ?? 'No device update yet'}';
    return Card(
      elevation: 0,
      color: cs.surfaceContainerHighest,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        child: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: color.withValues(alpha: 0.15),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Icon(_icon(), color: color, size: 22),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '${power.source.label}  •  Battery ${power.batteryPercent}%',
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  Text(
                    detail,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: statusOnline
                          ? cs.onSurfaceVariant
                          : Colors.orange.shade800,
                      fontWeight: statusOnline
                          ? FontWeight.w400
                          : FontWeight.w700,
                    ),
                  ),
                  if (!statusOnline)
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
              ),
            ),
            StatusBadge(label: statusLabel, level: statusLevel),
          ],
        ),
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
  final dynamic reading;
  final double ambientTemp;
  final bool coolingNeeded;
  final bool critical;
  final bool warm;
  final double? feedLevelOverride;
  final double? airQualityValue;
  const _SensorGrid({
    required this.reading,
    required this.ambientTemp,
    required this.coolingNeeded,
    required this.critical,
    required this.warm,
    required this.feedLevelOverride,
    required this.airQualityValue,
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

    final feedLevel = feedLevelOverride ?? (reading.feedLevel as double);
    final airStatus = airQualityValue == null
        ? 'Waiting'
        : airQualityValue! > 200
        ? 'Poor'
        : airQualityValue! > 100
        ? 'Warning'
        : airQualityValue! > 50
        ? 'Moderate'
        : 'Good';
    final airColor = airQualityValue == null
        ? Colors.blue.shade600
        : airQualityValue! > 200
        ? Colors.red.shade600
        : airQualityValue! > 100
        ? Colors.orange.shade700
        : airQualityValue! > 50
        ? Colors.blue.shade600
        : Colors.teal.shade600;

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
              ? 'Cooling ON'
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
        tile(
          'Humidity',
          '${(reading.humidity as double).toStringAsFixed(0)}%',
          Icons.water_outlined,
          Colors.indigo.shade500,
          onTap: () => GoRouter.of(context).go('/app/sensors/temperature'),
        ),
        tile(
          'Air Quality',
          airQualityValue?.toStringAsFixed(0) ?? '--',
          Icons.air,
          airColor,
          sub: airStatus,
          onTap: () => GoRouter.of(context).go('/app/sensors/air'),
        ),
      ],
    );
  }
}

// ── Daily feed chart ─────────────────────────────────────────────────────────

class _DailyFeedChart extends StatelessWidget {
  final List<dynamic> history;
  const _DailyFeedChart({required this.history});

  String _day(DateTime dt) =>
      ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'][dt.weekday - 1];

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final feedColor = Colors.green.shade500;

    final groups = history.asMap().entries.map((e) {
      final c = e.value;
      return BarChartGroupData(
        x: e.key,
        barRods: [
          BarChartRodData(
            toY: (c.feedGrams as int) / 1000.0,
            color: feedColor,
            width: 14,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(4)),
          ),
        ],
      );
    }).toList();

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: SizedBox(
          height: 160,
          child: BarChart(
            BarChartData(
              maxY: 8,
              barGroups: groups,
              alignment: BarChartAlignment.spaceAround,
              gridData: FlGridData(
                show: true,
                drawVerticalLine: false,
                horizontalInterval: 2,
                getDrawingHorizontalLine: (_) => FlLine(
                  color: theme.dividerColor.withValues(alpha: 0.3),
                  strokeWidth: 1,
                ),
              ),
              borderData: FlBorderData(show: false),
              titlesData: FlTitlesData(
                bottomTitles: AxisTitles(
                  sideTitles: SideTitles(
                    showTitles: true,
                    getTitlesWidget: (v, _) {
                      final idx = v.toInt();
                      if (idx < 0 || idx >= history.length) {
                        return const SizedBox.shrink();
                      }
                      return Text(
                        _day(history[idx].date as DateTime),
                        style: theme.textTheme.labelSmall?.copyWith(
                          fontSize: 9,
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      );
                    },
                  ),
                ),
                leftTitles: AxisTitles(
                  sideTitles: SideTitles(
                    showTitles: true,
                    reservedSize: 28,
                    interval: 2,
                    getTitlesWidget: (v, _) => Text(
                      '${v.toStringAsFixed(0)}kg',
                      style: theme.textTheme.labelSmall?.copyWith(
                        fontSize: 8,
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                ),
                topTitles: const AxisTitles(
                  sideTitles: SideTitles(showTitles: false),
                ),
                rightTitles: const AxisTitles(
                  sideTitles: SideTitles(showTitles: false),
                ),
              ),
              barTouchData: BarTouchData(
                touchTooltipData: BarTouchTooltipData(
                  getTooltipColor: (_) => theme.colorScheme.inverseSurface,
                  getTooltipItem: (group, gi, rod, ri) => BarTooltipItem(
                    '${rod.toY.toStringAsFixed(1)} kg',
                    TextStyle(
                      color: theme.colorScheme.onInverseSurface,
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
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
              style: theme.textTheme.bodyMedium
                  ?.copyWith(fontWeight: FontWeight.w600),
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
