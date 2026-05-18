import 'dart:async';

import 'package:flutter/material.dart';

import '../models/dispense_event.dart';
import '../models/pig.dart';
import '../services/mock_iot_service.dart';
import '../widgets/dispense_event_tile.dart';

/// Shows the autonomous feed dispenser status (objective 5).
///
/// Highlights:
///   * Live RFID identification + 15s SLA progress indicator.
///   * History of recent dispense events, including autonomous fallback.
///
/// TODO: replace with real dispense commands to ESP32 actuator.
class DispenserScreen extends StatefulWidget {
  const DispenserScreen({super.key});

  @override
  State<DispenserScreen> createState() => _DispenserScreenState();
}

class _DispenserScreenState extends State<DispenserScreen> {
  StreamSubscription<DispenseEvent>? _sub;
  DispenseEvent? _latest;
  Timer? _progressTimer;
  double _elapsed = 0;

  @override
  void initState() {
    super.initState();
    _latest = MockIotService.instance.recentDispenses.isNotEmpty
        ? MockIotService.instance.recentDispenses.first
        : null;
    _sub = MockIotService.instance.dispenses.listen(_onDispense);
  }

  void _onDispense(DispenseEvent e) {
    _progressTimer?.cancel();
    setState(() {
      _latest = e;
      _elapsed = 0;
    });
    _progressTimer = Timer.periodic(const Duration(milliseconds: 200), (t) {
      setState(() {
        _elapsed += 0.2;
        if (_elapsed >= e.durationSeconds) {
          t.cancel();
        }
      });
    });
  }

  @override
  void dispose() {
    _progressTimer?.cancel();
    _sub?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final recent = MockIotService.instance.recentDispenses;
    final latest = _latest;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Dispenser'),
        centerTitle: false,
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Card(
            elevation: 0,
            color: theme.colorScheme.primaryContainer,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
            ),
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(
                        Icons.nfc,
                        color: theme.colorScheme.onPrimaryContainer,
                      ),
                      const SizedBox(width: 10),
                      Text(
                        'Autonomous Dispenser',
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w800,
                          color: theme.colorScheme.onPrimaryContainer,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'Must finish dispensing within 15 seconds of RFID detection.',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onPrimaryContainer,
                    ),
                  ),
                  const SizedBox(height: 16),
                  if (latest == null)
                    Text(
                      'Waiting for first dispense event...',
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: theme.colorScheme.onPrimaryContainer,
                      ),
                    )
                  else
                    _LiveDispenseBody(
                      event: latest,
                      elapsedSeconds: _elapsed
                          .clamp(0.0, latest.durationSeconds)
                          .toDouble(),
                    ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 20),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: Text(
              'Recent Dispenses',
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          const SizedBox(height: 8),
          if (recent.isEmpty)
            Padding(
              padding: const EdgeInsets.all(16),
              child: Text(
                'No recent dispenses yet.',
                style: theme.textTheme.bodyMedium,
              ),
            )
          else
            ...recent.map((e) => DispenseEventTile(event: e)),
        ],
      ),
    );
  }
}

class _LiveDispenseBody extends StatelessWidget {
  final DispenseEvent event;
  final double elapsedSeconds;
  const _LiveDispenseBody({
    required this.event,
    required this.elapsedSeconds,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final onBg = theme.colorScheme.onPrimaryContainer;
    final progress = (elapsedSeconds / 15).clamp(0.0, 1.0);
    final finished = elapsedSeconds >= event.durationSeconds;
    final slaOk = event.metSlaTime;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          '${event.cageName}  •  ${event.grams} g ${event.feedType.label}',
          style: theme.textTheme.titleLarge?.copyWith(
            fontWeight: FontWeight.w800,
            color: onBg,
          ),
        ),
        const SizedBox(height: 10),
        ClipRRect(
          borderRadius: BorderRadius.circular(6),
          child: LinearProgressIndicator(
            value: progress,
            minHeight: 10,
            backgroundColor: onBg.withValues(alpha: 0.15),
          ),
        ),
        const SizedBox(height: 6),
        Text(
          finished
              ? 'Completed in ${event.durationSeconds.toStringAsFixed(1)}s '
                  '${slaOk ? "(within 15s SLA)" : "(OVER SLA)"}'
              : 'Dispensing... ${elapsedSeconds.toStringAsFixed(1)}s / '
                  '${event.durationSeconds.toStringAsFixed(1)}s',
          style: theme.textTheme.bodyMedium?.copyWith(color: onBg),
        ),
        if (event.autonomous)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(
              'Executed in autonomous mode (network down)',
              style: theme.textTheme.bodySmall?.copyWith(
                color: onBg,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
      ],
    );
  }
}
