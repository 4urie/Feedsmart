import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../auth/domain/user_permission.dart';
import '../../auth/presentation/auth_providers.dart';
import '../../cages/data/cages_repository.dart';
import '../../cages/domain/cage.dart';
import '../../iot/iot_providers.dart';
import '../data/feeder_repository.dart';
import '../domain/feeder_target.dart';

class BulkFeedingCard extends ConsumerWidget {
  const BulkFeedingCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final canManage =
        ref.watch(currentUserProvider)?.can(UserPermission.manageFeeding) ==
        true;
    if (!canManage) return const SizedBox.shrink();

    final options = _feederOptions(ref);
    final ready = options.where((option) => option.ready).length;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  Icons.rice_bowl_outlined,
                  color: Theme.of(context).colorScheme.primary,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    'Dispense across feeders',
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text('$ready of ${FeederTarget.all.length} feeders ready'),
            const SizedBox(height: 12),
            SizedBox(
              width: double.infinity,
              child: FilledButton(
                onPressed: () => _showBulkReview(context, ref, options),
                child: Row(
                  children: [
                    Icon(
                      ready == 0
                          ? Icons.info_outline
                          : Icons.playlist_add_check,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        ready == 0
                            ? 'Review feeder status'
                            : ready == options.length
                            ? 'Dispense all feeders'
                            : 'Dispense all ready feeders',
                        textAlign: TextAlign.center,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

List<_BulkFeederOption> _feederOptions(WidgetRef ref) {
  final cages = ref
      .watch(cagesNotifierProvider)
      .where((cage) => !cage.isArchived)
      .toList();
  final repository = ref.watch(feederRepositoryProvider);
  return FeederTarget.all
      .map((target) {
        final matches = cages
            .where(
              (cage) =>
                  FeederTarget.fromId(cage.feederId)?.deviceId ==
                  target.deviceId,
            )
            .toList();
        final cage = matches.length == 1 ? matches.single : null;
        String? reason;
        if (matches.isEmpty) {
          reason = 'No active cage assigned';
        } else if (matches.length > 1) {
          reason = 'More than one active cage is assigned';
        }

        if (reason == null && repository != null) {
          final status = ref.watch(feederStatusProvider(target.number));
          if (status.hasError) {
            reason = 'Could not check feeder status';
          } else if (status.valueOrNull == null) {
            reason = 'Checking feeder';
          } else {
            reason = status.valueOrNull!.unavailableReason(target);
          }
        }
        return _BulkFeederOption(
          target: target,
          cage: cage,
          reason: reason,
          demo: repository == null,
        );
      })
      .toList(growable: false);
}

class _BulkFeederOption {
  const _BulkFeederOption({
    required this.target,
    required this.cage,
    required this.reason,
    required this.demo,
  });

  final FeederTarget target;
  final Cage? cage;
  final String? reason;
  final bool demo;

  bool get ready => cage != null && reason == null;
}

class _BulkSelection {
  const _BulkSelection({required this.option, required this.grams});

  final _BulkFeederOption option;
  final int grams;
}

Future<void> _showBulkReview(
  BuildContext context,
  WidgetRef ref,
  List<_BulkFeederOption> options,
) async {
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (context) => _BulkReviewSheet(
      options: options,
      onSubmit: (selections) => _submitBatch(ref, selections),
    ),
  );
}

Future<Map<int, String>> _submitBatch(
  WidgetRef ref,
  List<_BulkSelection> selections,
) async {
  final results = <int, String>{};
  final repository = ref.read(feederRepositoryProvider);

  // Queue each device independently. A failure for one device does not hide
  // whether commands for the other selected feeders were accepted.
  for (final selection in selections) {
    final option = selection.option;
    final cage = option.cage!;
    try {
      if (repository == null) {
        final demo = ref.read(mockIotServiceProvider);
        if (demo.feederMotorOn) {
          results[option.target.number] = 'Demo feeder is busy';
          continue;
        }
        demo.feedNow(
          cageId: cage.id,
          cageName: cage.name,
          feederId: cage.feederId,
          grams: selection.grams,
          durationSeconds: 0.25,
        );
        await Future<void>.delayed(const Duration(milliseconds: 350));
        results[option.target.number] =
            'Simulation completed: ${selection.grams} g';
      } else {
        await repository.enqueue(
          cageId: cage.id,
          expectedFeederId: cage.feederId,
          grams: selection.grams,
        );
        ref.invalidate(feederStatusProvider(option.target.number));
        results[option.target.number] = 'Command queued';
      }
    } on FormatException catch (error) {
      results[option.target.number] = error.message;
    } on PostgrestException catch (error) {
      results[option.target.number] = error.message;
    } catch (_) {
      results[option.target.number] = 'Could not queue command';
    }
  }
  return results;
}

class _BulkReviewSheet extends ConsumerStatefulWidget {
  const _BulkReviewSheet({required this.options, required this.onSubmit});

  final List<_BulkFeederOption> options;
  final Future<Map<int, String>> Function(List<_BulkSelection>) onSubmit;

  @override
  ConsumerState<_BulkReviewSheet> createState() => _BulkReviewSheetState();
}

class _BulkReviewSheetState extends ConsumerState<_BulkReviewSheet> {
  final Map<int, TextEditingController> _amounts = {};
  final Set<int> _selected = {};
  late List<_BulkFeederOption> _options;
  Map<int, String>? _results;
  bool _sending = false;

  @override
  void initState() {
    super.initState();
    _options = widget.options;
    for (final option in widget.options) {
      _amounts[option.target.number] = TextEditingController(text: '500');
      _selected.add(option.target.number);
    }
  }

  @override
  void dispose() {
    for (final controller in _amounts.values) {
      controller.dispose();
    }
    super.dispose();
  }

  List<_BulkSelection> get _selections => _options
      .where(
        (option) => _selected.contains(option.target.number) && option.ready,
      )
      .map((option) {
        final grams = int.tryParse(_amounts[option.target.number]!.text.trim());
        if (grams == null || grams < 20) return null;
        return _BulkSelection(option: option, grams: grams);
      })
      .whereType<_BulkSelection>()
      .toList();

  bool get _hasInvalidAmount => _options.any((option) {
    if (!_selected.contains(option.target.number) || !option.ready) {
      return false;
    }
    final grams = int.tryParse(_amounts[option.target.number]!.text.trim());
    return grams == null || grams < 20;
  });

  Future<void> _reviewAndSend() async {
    final selections = _selections;
    if (selections.isEmpty || _hasInvalidAmount) return;
    final demo = selections.first.option.demo;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(demo ? 'Confirm simulated feeding' : 'Confirm dispensing'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              demo
                  ? 'Run these feed requests on the simulated feeders?'
                  : 'Send these separate feeder commands?',
            ),
            const SizedBox(height: 12),
            ...selections.map(
              (selection) => Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Text(
                  '${selection.option.target.label} · ${selection.option.cage!.name}: ${selection.grams} g',
                ),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(demo ? 'Run simulation' : 'Confirm dispense'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() => _sending = true);
    final results = await widget.onSubmit(selections);
    if (mounted) {
      setState(() {
        _results = results;
        _sending = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    _options = _feederOptions(ref);
    final readyCount = _options.where((option) => option.ready).length;
    final demo = _options.first.demo;
    return Padding(
      padding: EdgeInsets.fromLTRB(
        20,
        20,
        20,
        16 + MediaQuery.viewInsetsOf(context).bottom,
      ),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              demo ? 'Simulate feeding' : 'Dispense all ready feeders',
              style: Theme.of(context).textTheme.titleLarge,
            ),
            const SizedBox(height: 6),
            Text(
              demo
                  ? 'Demo mode. Select a feeder and enter a test quantity.'
                  : 'Review each amount. Commands are queued separately and results are reported per feeder.',
            ),
            const SizedBox(height: 12),
            if (!demo || _results == null) ..._options.map(_buildFeederRow),
            if (readyCount == 0)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 12),
                child: Text('No feeders are ready to dispense.'),
              ),
            if (_hasInvalidAmount)
              const Padding(
                padding: EdgeInsets.only(bottom: 8),
                child: Text('Enter at least 20 g for each selected feeder.'),
              ),
            if (_results != null) ...[
              const Divider(height: 24),
              Text(
                'Submission results',
                style: Theme.of(context).textTheme.titleMedium,
              ),
              ..._options
                  .where(
                    (option) => _results!.containsKey(option.target.number),
                  )
                  .map((option) {
                    final result = _results![option.target.number]!;
                    final liveResult = _liveResult(option, result);
                    return ListTile(
                      contentPadding: EdgeInsets.zero,
                      dense: true,
                      title: Text(option.target.label),
                      subtitle: Text(liveResult),
                      leading: Icon(
                        result == 'Command queued' ||
                                result.startsWith('Simulation completed') ||
                                liveResult.startsWith('Completed')
                            ? Icons.check_circle_outline
                            : liveResult == 'Feeding' ||
                                  liveResult == 'Waiting for feeder'
                            ? Icons.hourglass_top
                            : Icons.error_outline,
                      ),
                    );
                  }),
            ],
            const SizedBox(height: 8),
            SizedBox(
              width: double.infinity,
              child: FilledButton(
                onPressed: _sending
                    ? null
                    : _results != null
                    ? () => Navigator.pop(context)
                    : _selections.isEmpty || _hasInvalidAmount
                    ? null
                    : _reviewAndSend,
                child: _sending
                    ? const SizedBox.square(
                        dimension: 20,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : Text(
                        _results == null
                            ? demo && _selections.length == 1
                                  ? 'Review 1 simulated command'
                                  : 'Review ${_selections.length} commands'
                            : 'Done',
                      ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildFeederRow(_BulkFeederOption option) {
    final number = option.target.number;
    final result = _results?[number];
    final enabled = option.ready && !_sending && _results == null;
    return Card(
      margin: const EdgeInsets.symmetric(vertical: 5),
      child: Padding(
        padding: const EdgeInsets.all(10),
        child: Column(
          children: [
            Row(
              children: [
                Checkbox(
                  value: _selected.contains(number),
                  onChanged: enabled
                      ? (value) => setState(() {
                          if (value == true) {
                            _selected.add(number);
                          } else {
                            _selected.remove(number);
                          }
                        })
                      : null,
                ),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '${option.target.label}${option.demo ? ' · Demo' : ''}',
                      ),
                      Text(
                        option.cage?.name ?? option.reason ?? 'Unavailable',
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ],
                  ),
                ),
              ],
            ),
            if (result != null || !option.ready)
              Padding(
                padding: const EdgeInsets.only(left: 48, right: 8, bottom: 4),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    result ?? option.reason ?? 'Unavailable',
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                    softWrap: true,
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ),
              ),
            if (option.ready)
              Padding(
                padding: const EdgeInsets.only(left: 48, right: 8, bottom: 4),
                child: TextField(
                  controller: _amounts[number],
                  enabled: enabled && _selected.contains(number),
                  keyboardType: TextInputType.number,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                  decoration: const InputDecoration(
                    labelText: 'Dispense amount',
                    suffixText: 'g',
                    helperText: '20 g minimum',
                    isDense: true,
                  ),
                  onChanged: (_) => setState(() {}),
                ),
              ),
          ],
        ),
      ),
    );
  }

  String _liveResult(_BulkFeederOption option, String result) {
    if (result != 'Command queued' || option.demo) return result;
    final state = ref.watch(feederStatusProvider(option.target.number));
    final snapshot = state.valueOrNull;
    if (state.hasError) return 'Queued · status refresh failed';
    if (snapshot == null) return 'Queued · checking status';
    switch (snapshot.commandStatus) {
      case 'pending':
        return 'Waiting for feeder';
      case 'processing':
        return 'Feeding';
      case 'done':
        final actual = snapshot.dispensedGrams;
        return actual == null
            ? 'Completed · actual weight not measured'
            : 'Completed · ${actual.toStringAsFixed(0)} g dispensed';
      case 'failed':
        return 'Failed · ${snapshot.resultReason ?? 'check feeder'}';
      default:
        return 'Command queued';
    }
  }
}
