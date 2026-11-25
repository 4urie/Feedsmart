import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../cages/domain/cage.dart';
import '../../iot/iot_providers.dart';
import '../../auth/domain/user_permission.dart';
import '../../auth/presentation/auth_providers.dart';
import '../data/feeder_repository.dart';
import '../domain/feeder_target.dart';
import 'empty_feeder_control.dart';

class FeederControlCard extends ConsumerStatefulWidget {
  final Cage cage;
  const FeederControlCard({super.key, required this.cage});

  @override
  ConsumerState<FeederControlCard> createState() => _FeederControlCardState();
}

class _FeederControlCardState extends ConsumerState<FeederControlCard> {
  final _amount = TextEditingController(text: '50');
  final double _seconds = 5;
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

    final lightCardTheme = Theme.of(context).copyWith(
      colorScheme: ColorScheme.fromSeed(
        seedColor: const Color(0xFF287A40),
        brightness: Brightness.light,
      ),
      textTheme: Theme.of(context).textTheme.apply(
        bodyColor: const Color(0xFF173C27),
        displayColor: const Color(0xFF173C27),
      ),
    );
    return Theme(
      data: lightCardTheme,
      child: Card(
        color: Colors.white,
        surfaceTintColor: Colors.transparent,
        elevation: 2,
        shadowColor: const Color(0x1A286440),
        margin: const EdgeInsets.symmetric(vertical: 8),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(22),
          side: const BorderSide(color: Color(0xFFDCECE0)),
        ),
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: const Color(0xFFECF8ED),
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: const Icon(
                      Icons.agriculture_outlined,
                      color: Color(0xFF317A45),
                      size: 22,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          target.label,
                          style: const TextStyle(
                            color: Color(0xFF173C27),
                            fontSize: 17,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          widget.cage.name,
                          style: const TextStyle(
                            color: Color(0xFF718477),
                            fontSize: 12,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 6),
                  _FeederBadge(
                    label: demo
                        ? 'Demo'
                        : statusError
                        ? 'Unavailable'
                        : snapshot == null
                        ? 'Checking'
                        : snapshot.isOnline
                        ? 'Online'
                        : 'Offline',
                    positive:
                        !demo && !statusError && snapshot?.isOnline == true,
                  ),
                ],
              ),
              const SizedBox(height: 20),
              if (!demo && canManage)
                EmptyFeederControl(
                  key: ValueKey(target.deviceId),
                  cageId: widget.cage.id,
                  deviceId: target.deviceId,
                  ready:
                      !statusError &&
                      snapshot?.isOnline == true &&
                      snapshot?.armed == false &&
                      snapshot?.isBusy == false &&
                      snapshot?.controlPending == false,
                ),
              _FeedingProgress(
                snapshot: _sending || (_justQueued && state.isLoading)
                    ? null
                    : snapshot,
                demo: demo,
                demoBusy: demoBusy,
                checking: _sending || (!demo && _justQueued && state.isLoading),
              ),
              if (!demo) ...[
                const SizedBox(height: 16),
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
                          (snapshot.isBusy &&
                              !(snapshot.firmwareVersion ==
                                      'managed-grams-1.0' &&
                                  snapshot.armed == true)) ||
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
              if (reason != null && !(snapshot?.isBusy ?? false))
                _FeederNotice(message: reason),
              if (snapshot?.commandStatus == 'failed')
                _FeederFailure(
                  reason: snapshot?.resultReason,
                  partial: snapshot?.isPartial == true,
                ),
              const SizedBox(height: 18),
              const Text(
                'DISPENSE AMOUNT',
                style: TextStyle(
                  color: Color(0xFF6E8174),
                  fontSize: 10,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 1,
                ),
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [300, 500, 1000]
                    .map(
                      (grams) => ActionChip(
                        label: Text('$grams g'),
                        backgroundColor: const Color(0xFFF4FAF4),
                        side: const BorderSide(color: Color(0xFFD5EBD9)),
                        labelStyle: const TextStyle(
                          color: Color(0xFF317A45),
                          fontWeight: FontWeight.w600,
                        ),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                        onPressed: blocked
                            ? null
                            : () => setState(() => _amount.text = '$grams'),
                      ),
                    )
                    .toList(),
              ),
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: TextField(
                  controller: _amount,
                  enabled: !blocked,
                  keyboardType: TextInputType.number,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                  decoration: const InputDecoration(
                    labelText: 'Feed amount (g)',
                    helperText: '20–2000 g; measured by the feeder scale',
                    suffixText: 'g',
                    filled: true,
                    fillColor: Color(0xFFF9FCF9),
                    border: OutlineInputBorder(),
                  ),
                ),
              ),
              const SizedBox(height: 12),
              FilledButton.icon(
                onPressed: blocked ? null : () => _send(target),
                icon: const Icon(Icons.play_arrow),
                style: FilledButton.styleFrom(
                  backgroundColor: const Color(0xFF287A40),
                  foregroundColor: Colors.white,
                  minimumSize: const Size.fromHeight(50),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                ),
                label: Text(
                  _sending
                      ? 'Sending...'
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
                      : () =>
                            ref.invalidate(feederStatusProvider(target.number)),
                  icon: const Icon(Icons.refresh),
                  label: const Text('Refresh status'),
                ),
            ],
          ),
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
    if (grams == null || grams < 20 || grams > 2000) {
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
              grams: grams,
              durationSeconds: _seconds,
            );
      } else {
        await repository.enqueue(
          cageId: widget.cage.id,
          expectedFeederId: widget.cage.feederId,
          grams: grams,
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
      _showSendFailure(e.message);
    } on PostgrestException catch (e) {
      _showSendFailure('Command rejected: ${e.message}');
      if (mounted) ref.invalidate(feederStatusProvider(target.number));
    } catch (_) {
      if (mounted) {
        _showSendFailure(
          'Could not confirm the command. Refresh status before trying again.',
        );
        ref.invalidate(feederStatusProvider(target.number));
      }
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  void _showSendFailure(String message) {
    if (!mounted) return;
    setState(() => _message = message);
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }
}

class _FeederBadge extends StatelessWidget {
  const _FeederBadge({required this.label, this.positive = false});

  final String label;
  final bool positive;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
    decoration: BoxDecoration(
      color: positive ? const Color(0xFFE8F6E9) : const Color(0xFFF1F4F1),
      borderRadius: BorderRadius.circular(30),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 6,
          height: 6,
          decoration: BoxDecoration(
            color: positive ? const Color(0xFF4BA75B) : const Color(0xFF89988B),
            shape: BoxShape.circle,
          ),
        ),
        const SizedBox(width: 6),
        Flexible(
          child: Text(
            label,
            style: TextStyle(
              color: positive
                  ? const Color(0xFF287A40)
                  : const Color(0xFF657469),
              fontSize: 11,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
      ],
    ),
  );
}

class _FeedingProgress extends StatelessWidget {
  const _FeedingProgress({
    required this.snapshot,
    required this.demo,
    required this.demoBusy,
    required this.checking,
  });
  final FeederSnapshot? snapshot;
  final bool demo;
  final bool demoBusy;
  final bool checking;

  @override
  Widget build(BuildContext context) {
    final status = snapshot?.commandStatus;
    final requested = snapshot?.requestedGrams;
    final measured = snapshot?.dispensedGrams;
    final lastSettled = snapshot?.lastSettledGrams;
    final hasTarget = requested != null && requested.isFinite && requested > 0;
    final hasMeasured = measured != null && measured.isFinite && measured >= 0;
    final hasLastSettled =
        status == 'failed' &&
        !hasMeasured &&
        lastSettled != null &&
        lastSettled.isFinite &&
        lastSettled >= 0;
    final displayedGrams = hasMeasured
        ? measured
        : hasLastSettled
        ? lastSettled
        : null;
    final estimatedGrams = status == 'done' && hasMeasured && measured > 0
        ? measured + (hasTarget && requested <= 400 ? 50 : 30)
        : null;
    final partial = snapshot?.isPartial == true;
    final label = checking
        ? 'Checking command'
        : !demo && snapshot == null
        ? 'Checking status'
        : demo
        ? (demoBusy ? 'Demo feeding' : 'Demo mode')
        : partial
        ? 'Partially dispensed'
        : switch (status) {
            'pending' => 'Waiting for feeder',
            'processing' => 'Acknowledged',
            'done' => 'Last feeding completed',
            'failed' => 'Failed',
            _ => 'No feeding command yet',
          };
    final progress = hasTarget && displayedGrams != null
        ? (displayedGrams / requested).clamp(0.0, 1.0)
        : null;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: const Color(0xFFF6FBF6),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFFE5F1E6)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              const Text(
                'FEEDING PROGRESS',
                style: TextStyle(
                  color: Color(0xFF718477),
                  fontSize: 10,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 1,
                ),
              ),
              _FeederBadge(label: label, positive: status == 'done'),
              if (snapshot?.quantityResult != null)
                _FeederBadge(
                  label: snapshot!.quantityResult!,
                  positive: snapshot!.quantityResult == 'Success',
                ),
            ],
          ),
          const SizedBox(height: 14),
          Wrap(
            crossAxisAlignment: WrapCrossAlignment.end,
            spacing: 5,
            children: [
              Text(
                estimatedGrams != null
                    ? estimatedGrams.toStringAsFixed(0)
                    : displayedGrams == null
                    ? '—'
                    : displayedGrams.toStringAsFixed(hasLastSettled ? 1 : 0),
                style: const TextStyle(
                  color: Color(0xFF173C27),
                  fontSize: 28,
                  height: 1.1,
                  fontWeight: FontWeight.w700,
                ),
              ),
              Text(
                '/ ${hasTarget ? requested.toStringAsFixed(0) : '—'} g',
                style: const TextStyle(
                  color: Color(0xFF829187),
                  fontSize: 15,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ],
          ),
          if (estimatedGrams != null) const Text('Estimated total'),
          if (estimatedGrams != null && hasTarget && estimatedGrams > requested)
            Text(
              'Estimated excess: ${(estimatedGrams - requested).toStringAsFixed(0)} g',
              style: const TextStyle(fontSize: 12),
            ),
          if (hasTarget)
            Text(
              'Requested: ${requested.toStringAsFixed(0)} g | '
              'Actual weight: ${hasMeasured ? '${measured.toStringAsFixed(0)} g' : 'not measured'}',
              style: const TextStyle(fontSize: 12),
            ),
          if (hasLastSettled)
            Text(
              'Last settled reading: ${lastSettled.toStringAsFixed(1)} g. '
              'Final amount unknown.',
              style: const TextStyle(fontSize: 12),
            ),
          const SizedBox(height: 12),
          ClipRRect(
            borderRadius: BorderRadius.circular(8),
            child: LinearProgressIndicator(
              value: progress ?? 0,
              minHeight: 7,
              backgroundColor: const Color(0xFFE2ECE3),
              color: const Color(0xFF6FBD74),
              semanticsLabel: hasLastSettled
                  ? 'Last settled feeding progress'
                  : progress == null
                  ? 'Waiting for measured dispense progress'
                  : 'Measured feeding progress',
            ),
          ),
          const SizedBox(height: 8),
          Text(
            hasTarget && hasLastSettled
                ? 'Remaining based on last reading: ${(requested - lastSettled).clamp(0.0, double.infinity).toStringAsFixed(1)} g'
                : hasTarget && hasMeasured
                ? 'Remaining: ${(requested - measured).clamp(0.0, double.infinity).toStringAsFixed(0)} g'
                : status == 'processing'
                ? 'The feeder is measuring how much feed leaves the hopper.'
                : status == 'pending'
                ? 'Waiting for the feeder to acknowledge.'
                : status == 'done'
                ? 'Dispense completed. The feeder has no final weight reading.'
                : 'The feeder stops after the requested weight leaves the hopper.',
            style: const TextStyle(color: Color(0xFF6D8072), fontSize: 12),
          ),
        ],
      ),
    );
  }
}

class _FeederNotice extends StatelessWidget {
  const _FeederNotice({required this.message});
  final String message;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 12),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Icon(Icons.info_outline, size: 17, color: Color(0xFF8A7651)),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            message,
            style: const TextStyle(color: Color(0xFF725F40), fontSize: 12),
          ),
        ),
      ],
    ),
  );
}

class _FeederFailure extends StatelessWidget {
  const _FeederFailure({required this.reason, required this.partial});
  final String? reason;
  final bool partial;

  @override
  Widget build(BuildContext context) {
    final detail = reason?.trim();
    final description = switch (detail?.toLowerCase()) {
      'no feed flow' => 'Feed flow stopped before the target.',
      'time limit reached' => 'The feeding time limit was reached.',
      'motor timing fault' => 'The motor exceeded its allowed run time.',
      'emergency stop' => 'Feeding was stopped by the controller.',
      'amount exceeded tolerance' =>
        'The measured portion exceeded the tolerance.',
      _ =>
        detail == null || detail.isEmpty
            ? 'The feeder reported a problem without a reason.'
            : detail,
    };
    return Container(
      margin: const EdgeInsets.only(top: 12),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: const Color(0xFFFFFAF1),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFF1E4CC)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(
            Icons.warning_amber_rounded,
            color: Color(0xFF9B7438),
            size: 18,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  partial ? 'Portion incomplete' : 'Feeding stopped',
                  style: const TextStyle(
                    color: Color(0xFF74572F),
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                Text(
                  description,
                  style: const TextStyle(
                    color: Color(0xFF806C4E),
                    fontSize: 12,
                  ),
                ),
                if (detail != null && detail.isNotEmpty)
                  InkWell(
                    onTap: () => showDialog<void>(
                      context: context,
                      builder: (context) => AlertDialog(
                        title: const Text('Feeder result'),
                        content: SingleChildScrollView(
                          child: SelectableText(detail),
                        ),
                        actions: [
                          TextButton(
                            onPressed: () => Navigator.pop(context),
                            child: const Text('Close'),
                          ),
                        ],
                      ),
                    ),
                    child: const Padding(
                      padding: EdgeInsets.only(top: 6, bottom: 3),
                      child: Text(
                        'View details',
                        style: TextStyle(
                          color: Color(0xFF287A40),
                          fontWeight: FontWeight.w700,
                          fontSize: 12,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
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
              final online = snapshot?.connectionLabel == 'Online';
              final label = demo
                  ? 'Demo mode'
                  : state.hasError
                  ? 'Status unavailable'
                  : state.isLoading && snapshot == null
                  ? 'Connecting...'
                  : snapshot?.connectionLabel ?? 'Offline';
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
