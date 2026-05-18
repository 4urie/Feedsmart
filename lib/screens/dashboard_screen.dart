import 'package:flutter/material.dart';
import 'dart:async';

import '../models/analysis_result.dart';
import '../models/sensor_reading.dart';
import '../api_service.dart';
import '../services/mock_iot_service.dart';
import '../widgets/analysis_badge.dart';
import '../widgets/sensor_card.dart';
import '../widgets/system_status_banner.dart';

class DashboardScreen extends StatefulWidget {
  const DashboardScreen({super.key});

  @override
  State<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends State<DashboardScreen> {
  TempData? _apiTemp;
  String? _tempError;
  DateTime? _lastApiSync;
  Timer? _tempTimer;
  bool _isFetchingTemp = false;

  String _formatTime(DateTime dt) {
    final h = dt.hour.toString().padLeft(2, '0');
    final m = dt.minute.toString().padLeft(2, '0');
    final s = dt.second.toString().padLeft(2, '0');
    return '$h:$m:$s';
  }

  @override
  void initState() {
    super.initState();
    _fetchApiTemp();
    _tempTimer = Timer.periodic(
      const Duration(seconds: 1),
      (_) => _fetchApiTemp(),
    );
  }

  Future<void> _fetchApiTemp() async {
    if (_isFetchingTemp) return;
    _isFetchingTemp = true;
    try {
      final data = await ApiService.fetchTemp();
      if (!mounted) return;
      setState(() {
        _apiTemp = data;
        _tempError = null;
        _lastApiSync = DateTime.now();
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _tempError = e.toString();
      });
    } finally {
      _isFetchingTemp = false;
    }
  }

  @override
  void dispose() {
    _tempTimer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final service = MockIotService.instance;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Dashboard'),
        centerTitle: false,
      ),
      body: StreamBuilder<SensorReading>(
        stream: service.readings,
        initialData: service.lastReading,
        builder: (context, snapshot) {
          final r = snapshot.data;
          if (r == null) {
            return const Center(child: CircularProgressIndicator());
          }
          final analysis = AnalysisResult.analyze(r);
          return RefreshIndicator(
            onRefresh: () async {
              await Future<void>.delayed(const Duration(milliseconds: 300));
            },
            child: ListView(
              padding: const EdgeInsets.all(16),
              children: [
                _HeaderCard(reading: r),
                if (_tempError != null) ...[
                  const SizedBox(height: 12),
                  _OfflineBadge(message: _tempError!),
                ],
                const SizedBox(height: 12),
                const SystemStatusBanner(),
                const SizedBox(height: 12),
                AnalysisBadge(result: analysis),
                const SizedBox(height: 16),
                GridView.count(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  crossAxisCount: 2,
                  mainAxisSpacing: 12,
                  crossAxisSpacing: 12,
                  childAspectRatio: 1.15,
                  children: [
                    SensorCard(
                      label: 'Feed Level',
                      value: '${r.feedLevel.toStringAsFixed(0)}%',
                      icon: Icons.grass,
                      color: Colors.green.shade700,
                    ),
                    SensorCard(
                      label: 'Water Level',
                      value: '${r.waterLevel.toStringAsFixed(0)}%',
                      icon: Icons.water_drop,
                      color: Colors.blue.shade600,
                    ),
                    SensorCard(
                      label: 'Temperature',
                      value: _apiTemp != null
                          ? '${_apiTemp!.temp.toStringAsFixed(1)}°C'
                          : (_tempError == null ? 'Loading...' : 'Unavailable'),
                      icon: Icons.thermostat,
                      color: Colors.orange.shade700,
                    ),
                    SensorCard(
                      label: 'Humidity',
                      value: '${r.humidity.toStringAsFixed(0)}%',
                      icon: Icons.air,
                      color: Colors.teal.shade600,
                    ),
                    SensorCard(
                      label: 'Weight',
                      value: _apiTemp != null
                          ? '${_apiTemp!.weight.toStringAsFixed(2)} kg'
                          : (_tempError == null ? 'Loading...' : 'Unavailable'),
                      icon: Icons.monitor_weight,
                      color: Colors.deepOrange.shade600,
                    ),
                    SensorCard(
                      label: 'RFID UID',
                      value: _apiTemp != null
                          ? (_apiTemp!.uid.isEmpty ? 'No tag' : _apiTemp!.uid)
                          : (_tempError == null ? 'Loading...' : 'Unavailable'),
                      icon: Icons.nfc,
                      color: Colors.purple.shade600,
                    ),
                    SensorCard(
                      label: 'Cooling',
                      value: analysis.coolingNeeded ? 'Needed' : 'OK',
                      icon: Icons.ac_unit,
                      color: analysis.coolingNeeded
                          ? Colors.blue.shade700
                          : Colors.grey.shade600,
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                Card(
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: ListTile(
                    leading: const Icon(Icons.info_outline),
                    title: const Text('Live dashboard data'),
                    subtitle: Text(
                      _tempError == null
                          ? 'The RFID module uniquely identifies each animal for registration, cage assignment, and record lookup.\n'
                              'RFID tag -> attached to animal\n'
                              'RFID reader -> scans tag\n'
                              'System -> gets UID\n'
                              'RFID -> WHO the pig is\n'
                              'Load Cell -> HOW MUCH the cage consumed\n'
                              'Cage 1 -> 1kg feed consumed\n'
                              'No per-pig feed division is recorded\n'
                              'Live API: ${ApiService.baseUrl}/data'
                              '${_lastApiSync == null ? '' : ' | Last sync: ${_formatTime(_lastApiSync!)}'}'
                          : 'FastAPI error: $_tempError',
                    ),
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}

class _HeaderCard extends StatelessWidget {
  final SensorReading reading;
  const _HeaderCard({required this.reading});

  String _formatTime(DateTime dt) {
    final h = dt.hour.toString().padLeft(2, '0');
    final m = dt.minute.toString().padLeft(2, '0');
    final s = dt.second.toString().padLeft(2, '0');
    return '$h:$m:$s';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      elevation: 0,
      color: theme.colorScheme.primaryContainer,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Row(
          children: [
            Icon(
              Icons.sensors,
              color: theme.colorScheme.onPrimaryContainer,
              size: 28,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Farm Overview',
                    style: theme.textTheme.titleMedium?.copyWith(
                      color: theme.colorScheme.onPrimaryContainer,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  Text(
                    'Last updated ${_formatTime(reading.timestamp)}',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onPrimaryContainer,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _OfflineBadge extends StatelessWidget {
  final String message;
  const _OfflineBadge({required this.message});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: theme.colorScheme.errorContainer,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          Icon(
            Icons.wifi_off,
            color: theme.colorScheme.onErrorContainer,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              'API offline: $message',
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onErrorContainer,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
