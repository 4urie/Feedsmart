import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../cages/domain/cage.dart';
import '../../iot/iot_providers.dart';
import '../../auth/domain/user_permission.dart';
import '../../auth/presentation/auth_providers.dart';
import '../data/feeder_repository.dart';
import '../domain/feeder_target.dart';

class FeederControlCard extends ConsumerStatefulWidget {
  final Cage cage;
  const FeederControlCard({super.key, required this.cage});

  @override
  ConsumerState<FeederControlCard> createState() => _FeederControlCardState();
}

class _FeederControlCardState extends ConsumerState<FeederControlCard> {
  final _amount = TextEditingController(text: '50');
  double _seconds = 5;
  bool _sending = false;
  String? _message;
  bool _justQueued = false;

  @override
  void dispose() {
    _amount.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final target = FeederTarget.fromId(widget.cage.feederId);
    if (target == null) {
      return const Card(
        child: Padding(
          padding: EdgeInsets.all(16),
          child: Text(
            'Assign this cage to Feeder 1, 2 or 3 to enable feeding.',
          ),
        ),
      );
    }
    final repository = ref.watch(feederRepositoryProvider);
    final demo = repository == null;
    final state = ref.watch(feederStatusProvider(target.number));
    final snapshot = state.valueOrNull;
    final timed =
        !demo && target.usesManagedScale && snapshot?.calibrated != true;
    final statusError = state.hasError;
    final canManage =
        ref.watch(currentUserProvider)?.can(UserPermission.manageFeeding) ==
        true;
    final reason = demo
        ? null
        : statusError
        ? 'Unable to check this feeder. Check your connection and retry.'
        : snapshot == null
        ? 'Checking feederâ€¦'
        : snapshot.unavailableReason(target);
    final demoBusy = demo && ref.watch(mockIotServiceProvider).feederMotorOn;
    final blocked =
        _sending ||
        reason != null ||
        demoBusy ||
        (!demo && _justQueued && state.isLoading);

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '${target.label} Â· ${widget.cage.name}',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 6),
            Text(
              demo
                  ? 'Demo mode â€” no hardware connected'
                  : statusError
                  ? 'Status unavailable'
                  : snapshot == null
                  ? 'Checking statusâ€¦'
                  : snapshot.isOnline
                  ? 'Online'
                  : 'Offline',
            ),
            if (!demo) ...[
              const SizedBox(height: 6),
              Text(snapshot?.commandLabel ?? 'Checking feeding statusâ€¦'),
            ],
            if (!demo && !target.usesManagedScale)
              const Padding(
                padding: EdgeInsets.only(top: 8),
                child: Text('Feeder 1 does not use the arm control.'),
              ),
            if (!demo && target.usesManagedScale) ...[
              const SizedBox(height: 8),
              Text(
                snapshot?.armed == null
                    ? 'Feeder state unknown'
                    : snapshot!.armed!
                    ? 'Feeding enabled'
                    : 'Feeding disabled',
              ),
              if (snapshot?.controlPending == true)
                const Text(
                  'Waiting for the controller to confirm the state change.',
                )
              else if (snapshot?.controlTimedOut == true)
                const Text(
                  'State request expired. Check the feeder and try again.',
                )
              else if (snapshot?.controlStatus == 'failed')
                const Text('The feeder rejected the state change.'),
              if (snapshot?.controlBootId == null && snapshot != null)
                const Text(
                  'Update this controller firmware to enable app control.',
                ),
              if (!canManage)
                const Text('Your account cannot change feeder state.'),
              OutlinedButton.icon(
                onPressed:
                    !canManage ||
                        _sending ||
                        statusError ||
                        snapshot == null ||
                        !snapshot.isOnline ||
                        snapshot.controlBootId == null ||
                        snapshot.armed == null ||
                        snapshot.isBusy ||
                        snapshot.controlPending ||
                        state.isLoading
                    ? null
                    : () => _setEnabled(target, !snapshot.armed!),
                icon: Icon(
                  snapshot?.armed == true
                      ? Icons.lock_outline
                      : Icons.lock_open,
                ),
                label: Text(
                  snapshot?.armed == true
                      ? 'Disable feeding'
                      : 'Enable feeding',
                ),
              ),
              const Text(
                'Changes apply when the feeder is idle. This is not an emergency stop.',
              ),
            ],
            if (reason != null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(reason),
              ),
            const SizedBox(height: 12),
            if (timed && !demo)
              const Text(
                'Scale uncalibrated: timed dispensing cannot measure grams.',
              ),
            if (target.number == 1) ...[
              const Text(
                'Feed by amount (500 g = 1/2 kg). Stops within 30 seconds.',
              ),
              Wrap(
                spacing: 8,
                children: [250, 500, 1000]
                    .map(
                      (grams) => ActionChip(
                        label: Text('$grams g'),
                        onPressed: blocked
                            ? null
                            : () => setState(() => _amount.text = '$grams'),
                      ),
                    )
                    .toList(),
              ),
              if (snapshot?.dispensedGrams != null)
                Text(
                  'Last measured amount: ${snapshot!.dispensedGrams!.toStringAsFixed(0)} g',
                ),
              if (snapshot?.resultReason != null)
                Text('Result: ${snapshot!.resultReason}'),
            ],
            if (!timed)
              TextField(
                controller: _amount,
                enabled: !blocked,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                  labelText: 'Feed amount (g)',
                  helperText: '20â€“2000 g per portion',
                ),
              ),
            if (timed && !demo) ...[
              Text('Motor duration: ${_seconds.round()} seconds'),
              Slider(
                value: _seconds,
                min: 1,
                max: 30,
                divisions: 29,
                onChanged: blocked ? null : (v) => setState(() => _seconds = v),
              ),
            ],
            const SizedBox(height: 12),
            FilledButton.icon(
              onPressed: blocked ? null : () => _send(target),
              icon: const Icon(Icons.play_arrow),
              label: Text(
                _sending
                    ? 'Sendingâ€¦'
                    : demo
                    ? 'Simulate feeding'
                    : 'Dispense feed',
              ),
            ),
            if (_message != null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(_message!),
              ),
            if (!demo)
              TextButton.icon(
                onPressed: _sending
                    ? null
                    : () => ref.invalidate(feederStatusProvider(target.number)),
                icon: const Icon(Icons.refresh),
                label: const Text('Refresh status'),
              ),
          ],
        ),
      ),
    );
  }

  Future<void> _setEnabled(FeederTarget target, bool enabled) async {
    final repository = ref.read(feederRepositoryProvider);
    if (repository == null) return;
    setState(() {
      _sending = true;
      _message = null;
    });
    try {
      await repository.setEnabled(
        cageId: widget.cage.id,
        target: target,
        enabled: enabled,
      );
      if (!mounted) return;
      ref.invalidate(feederStatusProvider(target.number));
      setState(
        () => _message = 'Request sent. Waiting for the feeder to confirm.',
      );
    } catch (_) {
      if (!mounted) return;
      ref.invalidate(feederStatusProvider(target.number));
      setState(
        () => _message =
            'Could not confirm the request. Refresh status before trying again.',
      );
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  Future<void> _send(FeederTarget target) async {
    final grams = int.tryParse(_amount.text.trim());
    final timed =
        ref.read(feederRepositoryProvider) != null &&
        target.usesManagedScale &&
        ref.read(feederStatusProvider(target.number)).valueOrNull?.calibrated !=
            true;
    if (!timed && (grams == null || grams < 20 || grams > 2000)) {
      setState(() => _message = 'Enter a whole number from 20 to 2000 grams.');
      return;
    }
    setState(() {
      _sending = true;
      _message = null;
    });
    final repository = ref.read(feederRepositoryProvider);
    try {
      if (repository == null) {
        ref
            .read(mockIotServiceProvider)
            .feedNow(
              cageId: widget.cage.id,
              cageName: widget.cage.name,
              feederId: widget.cage.feederId,
              grams: grams ?? 50,
              durationSeconds: _seconds,
            );
      } else {
        await repository.enqueue(
          cageId: widget.cage.id,
          expectedFeederId: widget.cage.feederId,
          grams: !timed ? grams! : 0,
          durationSeconds: _seconds,
        );
        if (mounted) {
          _justQueued = true;
          ref.invalidate(feederStatusProvider(target.number));
        }
      }
      if (mounted) {
        setState(
          () => _message = repository == null
              ? 'Demo feeding started.'
              : 'Command sent. Follow its status above.',
        );
      }
    } on FormatException catch (e) {
      if (mounted) setState(() => _message = e.message);
    } catch (_) {
      if (mounted) {
        setState(
          () => _message =
              'Could not confirm the command. Refresh status before trying again.',
        );
        ref.invalidate(feederStatusProvider(target.number));
      }
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }
}

class FeederConnectionsCard extends ConsumerWidget {
  const FeederConnectionsCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final demo = ref.watch(feederRepositoryProvider) == null;
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(left: 4, bottom: 6),
          child: Text(
            'Feeder connections',
            style: theme.textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
        for (final target in FeederTarget.all)
          Builder(
            builder: (context) {
              final state = ref.watch(feederStatusProvider(target.number));
              final snapshot = state.valueOrNull;
              final online = snapshot?.isOnline == true;
              final label = demo
                  ? 'Demo mode'
                  : state.hasError
                  ? 'Status unavailable'
                  : state.isLoading && snapshot == null
                  ? 'Connecting...'
                  : online
                  ? 'Online'
                  : 'Offline';
              final color = demo || state.hasError || snapshot == null
                  ? theme.colorScheme.onSurfaceVariant
                  : online
                  ? Colors.green.shade700
                  : Colors.orange.shade800;
              return Card(
                child: ListTile(
                  leading: CircleAvatar(
                    backgroundColor: color.withValues(alpha: 0.12),
                    child: Icon(Icons.settings_remote, color: color),
                  ),
                  title: Text(
                    target.label,
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                  subtitle: Text(
                    !demo && !state.hasError && online
                        ? '$label ? ${snapshot!.commandLabel}'
                        : label,
                  ),
                  isThreeLine: !demo && !state.hasError && online,
                  trailing: IconButton(
                    tooltip: 'Refresh ${target.label}',
                    icon: const Icon(Icons.refresh),
                    onPressed: () =>
                        ref.invalidate(feederStatusProvider(target.number)),
                  ),
                ),
              );
            },
          ),
      ],
    );
  }
}
