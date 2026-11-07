import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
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
  int _durationSeconds = 5, _retryDurationSeconds = 5;

  Future<void> _send(bool start, {bool retry = false}) async {
    final repository = ref.read(coolingRepositoryProvider);
    if (repository == null || (_sending && start) || _stopping) return;
    final durationSeconds = retry ? _retryDurationSeconds : _durationSeconds;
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
    final allowed =
        ref.watch(currentUserProvider)?.can(UserPermission.manageCooling) ==
        true;
    final label = data.hasError
        ? 'ERROR'
        : status?.state.name.toUpperCase() ?? 'Checking controller...';
    final color = status?.state == CoolingState.running && !data.hasError
        ? Colors.blue.shade700
        : Theme.of(context).colorScheme.onSurface;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Water cooling',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 8),
            Text(
              label,
              style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                color: color,
                fontWeight: FontWeight.bold,
              ),
            ),
            Text(
              data.hasError
                  ? 'Controller status unavailable. Check Wi-Fi, sign-in and the cooling migration.'
                  : status?.detail ?? 'Waiting for controller acknowledgement.',
            ),
            const SizedBox(height: 8),
            const Text(
              'Start runs for the selected time, up to 20 seconds. Stop is a network command, not an emergency power cutoff.',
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
            DropdownButtonFormField<int>(
              initialValue: _durationSeconds,
              decoration: const InputDecoration(labelText: 'Cooling time'),
              items: List.generate(20, (index) {
                final seconds = index + 1;
                return DropdownMenuItem(
                  value: seconds,
                  child: Text(
                    '$seconds ${seconds == 1 ? 'second' : 'seconds'}',
                  ),
                );
              }),
              onChanged: _sending || _retryId != null || !allowed
                  ? null
                  : (value) => setState(() => _durationSeconds = value!),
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
                  ? () => _send(true)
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
