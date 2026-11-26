import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;
import '../../auth/domain/user_permission.dart';
import '../../auth/presentation/auth_providers.dart';
import '../data/cooling_repository.dart';
import '../domain/cooling_status.dart';

class CoolingControlCard extends ConsumerStatefulWidget {
  const CoolingControlCard({super.key});
  @override
  ConsumerState<CoolingControlCard> createState() => _CoolingControlCardState();
}

class _CoolingControlCardState extends ConsumerState<CoolingControlCard> {
  bool _sending = false;
  bool _stopping = false;
  int _operation = 0, _retryAck = 0;
  String? _error, _retryId;
  bool _retryStart = false;
  int _durationSeconds = 20, _retryDurationSeconds = 5;

  Future<void> _enableAutomatic(CoolingStatus status) async {
    final repository = ref.read(coolingRepositoryProvider);
    if (repository == null || _sending || !status.canEnableAutomatic) return;
    final operation = ++_operation;
    setState(() {
      _sending = true;
      _error = null;
    });
    try {
      await repository.enableAutomatic(
        expectedRevision: (status.row['automatic_revision'] as num).toInt(),
        expectedBootId: status.row['boot_id'] as String,
      );
      if (!mounted || operation != _operation) return;
      ref.invalidate(coolingStatusProvider);
    } catch (_) {
      if (!mounted || operation != _operation) return;
      setState(() {
        _error =
            'Automatic cooling could not be confirmed. Refresh the status, or send Stop to turn it off.';
      });
      ref.invalidate(coolingStatusProvider);
    } finally {
      if (mounted && operation == _operation) {
        setState(() {
          _sending = false;
        });
      }
    }
  }

  Future<void> _send(bool start, {bool retry = false, int? duration}) async {
    final repository = ref.read(coolingRepositoryProvider);
    if (repository == null || (_sending && start) || _stopping) return;
    final durationSeconds = retry
        ? _retryDurationSeconds
        : (duration ?? _durationSeconds);
    final operation = ++_operation;
    final id = retry ? _retryId! : CoolingRepository.requestId();
    final ack = retry
        ? _retryAck
        : (ref.read(coolingStatusProvider).valueOrNull?.row['ack_id'] as num?)
                  ?.toInt() ??
              0;
    setState(() {
      _sending = true;
      _stopping = !start;
      _error = null;
    });
    try {
      await repository.request(
        start: start,
        requestId: id,
        expectedAckId: ack,
        durationSeconds: durationSeconds,
      );
      if (!mounted || operation != _operation) return;
      setState(() {
        _retryId = null;
      });
      ref.invalidate(coolingStatusProvider);
    } catch (_) {
      if (!mounted || operation != _operation) return;
      setState(() {
        _retryId = id;
        _retryStart = start;
        _retryAck = ack;
        _retryDurationSeconds = durationSeconds;
        _error =
            'Request failed or its result is unknown. Retry the same request, or send Stop. Check the connection and cooling setup.';
      });
    } finally {
      if (mounted && operation == _operation) {
        setState(() {
          _sending = false;
          _stopping = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final data = ref.watch(coolingStatusProvider);
    final repository = ref.watch(coolingRepositoryProvider);
    final status = data.hasError ? null : data.valueOrNull;
    final connectionInterrupted =
        data.error is TimeoutException || data.error is http.ClientException;
    final reconnecting =
        connectionInterrupted || status?.waitingForReport == true;
    final remainingSeconds = status?.remainingSeconds;
    final supportsLongPulses = status?.supportsLongPulses == true;
    final maxDuration = supportsLongPulses ? 20 : 5;
    final selectedDuration = _durationSeconds.clamp(1, maxDuration);
    final allowed =
        ref.watch(currentUserProvider)?.can(UserPermission.manageCooling) ==
        true;
    final colors = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final label = reconnecting
        ? 'Reconnecting'
        : data.hasError
        ? 'Error'
        : switch (status?.state) {
            CoolingState.off =>
              status!.automaticEnabled
                  ? 'Automatic'
                  : status.canStart
                  ? 'Ready'
                  : 'Not ready',
            CoolingState.running =>
              remainingSeconds == null || status?.automaticRunning == false
                  ? 'Running'
                  : 'Running ($remainingSeconds s left)',
            CoolingState.starting => 'Starting',
            CoolingState.stopping => 'Stopping',
            CoolingState.error => 'Error',
            null => 'Checking',
          };
    final statusColor =
        !reconnecting && (status?.state == CoolingState.error || data.hasError)
        ? colors.error
        : colors.primary;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Wrap(
              spacing: 12,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(
                  'Water cooling',
                  style: textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 5,
                  ),
                  decoration: BoxDecoration(
                    color: statusColor.withValues(alpha: 0.1),
                    borderRadius: BorderRadius.circular(30),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.circle, size: 8, color: statusColor),
                      const SizedBox(width: 6),
                      Text(
                        label,
                        style: textTheme.labelMedium?.copyWith(
                          color: statusColor,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Text(
              connectionInterrupted
                  ? 'Retrying the status connection. Pump output cannot be confirmed.'
                  : data.hasError
                  ? 'Controller status unavailable. Check Wi-Fi, sign-in and the cooling migration.'
                  : status?.detail ?? 'Waiting for controller acknowledgement.',
            ),
            const SizedBox(height: 16),
            if (status?.automaticSupported == true) ...[
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Automatic cooling'),
                subtitle: Text(
                  'Object temperature above 34°C. Up to ${supportsLongPulses ? 20 : 5}s per pulse, 60s rest. Stops at 33°C. Stop Cooling also turns this off.',
                ),
                value: status!.automaticEnabled,
                onChanged:
                    allowed &&
                        repository != null &&
                        !_stopping &&
                        (status.automaticEnabled ||
                            (!_sending &&
                                _retryId == null &&
                                !data.isLoading &&
                                !data.hasError &&
                                status.canEnableAutomatic))
                    ? (enabled) =>
                          enabled ? _enableAutomatic(status) : _send(false)
                    : null,
              ),
              const SizedBox(height: 12),
            ] else
              const Text(
                'Automatic cooling requires updated controller firmware and database setup.',
              ),
            if (remainingSeconds != null &&
                status?.automaticRunning == false) ...[
              Text('Manual cooling countdown', style: textTheme.labelLarge),
              Text(
                remainingSeconds == 0
                    ? 'Waiting for controller to confirm stop'
                    : '$remainingSeconds ${remainingSeconds == 1 ? 'second' : 'seconds'} left',
                style: textTheme.headlineSmall?.copyWith(color: colors.primary),
              ),
              const SizedBox(height: 12),
            ],
            Text('Manual cooling duration', style: textTheme.labelLarge),
            Text('$selectedDuration seconds', style: textTheme.titleMedium),
            Slider(
              value: selectedDuration.toDouble(),
              min: 1,
              max: maxDuration.toDouble(),
              divisions: maxDuration - 1,
              label: '$selectedDuration seconds',
              semanticFormatterCallback: (value) => '${value.round()} seconds',
              onChanged:
                  allowed &&
                      !_sending &&
                      _retryId == null &&
                      status?.state == CoolingState.off
                  ? (value) => setState(() => _durationSeconds = value.round())
                  : null,
            ),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [const Text('1s'), Text('${maxDuration}s')],
            ),
            if (status?.fresh == true && !supportsLongPulses)
              const Text(
                'Update the controller firmware and database to use up to 20 seconds and see the countdown.',
              ),
            const SizedBox(height: 4),
            Text(
              'Stop is a network command, not an emergency power cutoff.',
              style: textTheme.bodySmall,
            ),
            if (status?.mosfetOnly == true)
              const Text(
                'MOSFET-only control: software timeout; no independent power cutoff.',
              ),
            if (!allowed) const Text('An active operator account is required.'),
            if (_sending)
              const Padding(
                padding: EdgeInsets.only(top: 8),
                child: Text('Sending request...'),
              ),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(_error!),
              ),
            const SizedBox(height: 12),
            FilledButton.icon(
              onPressed:
                  allowed &&
                      !_sending &&
                      _retryId == null &&
                      !data.isLoading &&
                      !data.hasError &&
                      status?.canStart == true
                  ? () => _send(true, duration: selectedDuration)
                  : null,
              icon: const Icon(Icons.water_drop),
              label: const Text('Start Cooling'),
            ),
            const SizedBox(height: 8),
            OutlinedButton.icon(
              onPressed: allowed && !_stopping && repository != null
                  ? () => _send(false)
                  : null,
              icon: const Icon(Icons.stop),
              label: const Text('Stop Cooling'),
            ),
            if (_retryId != null && allowed)
              TextButton(
                onPressed: _sending
                    ? null
                    : () => _send(_retryStart, retry: true),
                child: const Text('Retry same request'),
              ),
            TextButton(
              onPressed: () => ref.invalidate(coolingStatusProvider),
              child: const Text('Refresh cooling status'),
            ),
          ],
        ),
      ),
    );
  }
}
