import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../../models/pig.dart';
import '../../../features/activity/data/activity_repository.dart';
import '../../../features/cages/data/cages_repository.dart';
import '../data/pigs_repository.dart';
import '../../../core/supabase_config.dart';

class AddEditPigScreen extends ConsumerStatefulWidget {
  /// Pass an RFID to edit an existing pig; null means adding a new pig.
  final String? rfid;
  const AddEditPigScreen({super.key, this.rfid});

  @override
  ConsumerState<AddEditPigScreen> createState() => _AddEditPigScreenState();
}

class _AddEditPigScreenState extends ConsumerState<AddEditPigScreen> {
  final _formKey = GlobalKey<FormState>();

  static const _rfidDeviceId = 'esp32_1';
  static const _rfidPollInterval = Duration(seconds: 2);

  late final TextEditingController _rfidCtrl;
  late final TextEditingController _nameCtrl;
  late final TextEditingController _breedCtrl;
  late final TextEditingController _ageCtrl;
  late final TextEditingController _weightCtrl;
  late final TextEditingController _notesCtrl;

  Timer? _rfidPollTimer;
  String? _lastRfidScanId;

  PigStage _stage = PigStage.grower;
  FeedingStatus _status = FeedingStatus.canEatNow;
  String? _selectedCageId;
  bool _isEditing = false;

  @override
  void initState() {
    super.initState();
    final rfid = widget.rfid;
    _isEditing = rfid != null;
    Pig? existing;
    if (_isEditing) {
      existing = ref.read(pigsNotifierProvider.notifier).findByRfid(rfid!);
    }

    _rfidCtrl = TextEditingController(text: existing?.rfid ?? '');
    _nameCtrl = TextEditingController(text: existing?.name ?? '');
    _breedCtrl = TextEditingController(text: existing?.breed ?? '');
    _ageCtrl = TextEditingController(text: existing?.ageDays.toString() ?? '');
    _weightCtrl = TextEditingController(
      text: existing?.weightKg.toStringAsFixed(1) ?? '',
    );
    _notesCtrl = TextEditingController(text: existing?.notes ?? '');

    if (existing != null) {
      _stage = existing.stage;
      _status = existing.status;
      _selectedCageId = existing.cageId;
    }

    if (!_isEditing) {
      _pollRfidScan();
      _rfidPollTimer = Timer.periodic(
        _rfidPollInterval,
        (_) => _pollRfidScan(),
      );
    }
  }

  @override
  void dispose() {
    for (final c in [
      _rfidCtrl,
      _nameCtrl,
      _breedCtrl,
      _ageCtrl,
      _weightCtrl,
      _notesCtrl,
    ]) {
      c.dispose();
    }
    _rfidPollTimer?.cancel();
    super.dispose();
  }

  Future<void> _pollRfidScan() async {
    final client = SupabaseConfig.client;
    if (client == null || !mounted) return;

    try {
      final List<dynamic> rows = await client
          .from('rfid_scans')
          .select('id, uid, scanned_at')
          .eq('device_id', _rfidDeviceId)
          .order('scanned_at', ascending: false)
          .limit(1);

      if (rows.isNotEmpty) {
        final row = Map<String, dynamic>.from(rows.first as Map);
        final id = row['id']?.toString();
        final uid = (row['uid'] ?? '').toString();

        if (uid.isNotEmpty && id != _lastRfidScanId) {
          _lastRfidScanId = id;
          final nextText = uid.toUpperCase();
          _rfidCtrl.value = TextEditingValue(
            text: nextText,
            selection: TextSelection.collapsed(offset: nextText.length),
          );
          if (mounted) setState(() {});
        }
      }
    } catch (_) {
      // Ignore scan polling errors; the user can still type manually.
    }
  }

  void _save() {
    if (!(_formKey.currentState?.validate() ?? false)) return;

    final pig = Pig(
      rfid: _rfidCtrl.text.trim().toUpperCase(),
      name: _nameCtrl.text.trim(),
      breed: _breedCtrl.text.trim(),
      ageDays: int.tryParse(_ageCtrl.text) ?? 0,
      weightKg: double.tryParse(_weightCtrl.text) ?? 0,
      stage: _stage,
      status: _status,
      cageId: _selectedCageId,
      notes: _notesCtrl.text.trim(),
    );

    final notifier = ref.read(pigsNotifierProvider.notifier);
    if (_isEditing) {
      notifier.updatePig(pig);
      unawaited(
        ref
            .read(activityRepositoryProvider)
            .recordAudit(
              action: 'update_pig',
              entityType: 'pig',
              entityId: pig.rfid,
              entityName: pig.name,
              details: {
                'cage_id': pig.cageId,
                'stage': pig.stage.name,
                'feeding_status': pig.status.name,
              },
            ),
      );
    } else {
      notifier.addPig(pig);
      unawaited(
        ref
            .read(activityRepositoryProvider)
            .recordAudit(
              action: 'create_pig',
              entityType: 'pig',
              entityId: pig.rfid,
              entityName: pig.name,
              details: {
                'cage_id': pig.cageId,
                'stage': pig.stage.name,
                'feeding_status': pig.status.name,
              },
            ),
      );
    }

    // Sync cage assignment
    if (_selectedCageId != null) {
      ref
          .read(cagesNotifierProvider.notifier)
          .assignPig(_selectedCageId!, pig.rfid);
    }

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(_isEditing ? 'Pig updated.' : 'Pig "${pig.name}" added.'),
        backgroundColor: Colors.green.shade700,
      ),
    );
    context.pop();
  }

  @override
  Widget build(BuildContext context) {
    final cages = ref.watch(cagesNotifierProvider);

    return Scaffold(
      appBar: AppBar(
        title: Text(_isEditing ? 'Edit Pig' : 'Add New Pig'),
        actions: [TextButton(onPressed: _save, child: const Text('Save'))],
      ),
      body: Form(
        key: _formKey,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            _sectionLabel(context, 'Identification'),
            TextFormField(
              controller: _rfidCtrl,
              decoration: const InputDecoration(
                labelText: 'RFID Tag ID *',
                prefixIcon: Icon(Icons.nfc),
                hintText: 'e.g. RFID006',
              ),
              textCapitalization: TextCapitalization.characters,
              readOnly: _isEditing,
              validator: (v) =>
                  (v == null || v.trim().isEmpty) ? 'RFID is required' : null,
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _nameCtrl,
              decoration: const InputDecoration(
                labelText: 'Pig Name *',
                prefixIcon: Icon(Icons.pets),
              ),
              validator: (v) =>
                  (v == null || v.trim().isEmpty) ? 'Name is required' : null,
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _breedCtrl,
              decoration: const InputDecoration(
                labelText: 'Breed',
                prefixIcon: Icon(Icons.category_outlined),
                hintText: 'e.g. Landrace, Yorkshire',
              ),
            ),
            const SizedBox(height: 20),
            _sectionLabel(context, 'Physical Details'),
            Row(
              children: [
                Expanded(
                  child: TextFormField(
                    controller: _ageCtrl,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(
                      labelText: 'Age (days)',
                      prefixIcon: Icon(Icons.calendar_today_outlined),
                    ),
                    validator: (v) =>
                        (v != null && v.isNotEmpty && int.tryParse(v) == null)
                        ? 'Enter a number'
                        : null,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: TextFormField(
                    controller: _weightCtrl,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    decoration: const InputDecoration(
                      labelText: 'Weight (kg)',
                      prefixIcon: Icon(Icons.monitor_weight_outlined),
                    ),
                    validator: (v) =>
                        (v != null &&
                            v.isNotEmpty &&
                            double.tryParse(v) == null)
                        ? 'Enter a number'
                        : null,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 20),
            _sectionLabel(context, 'Stage & Status'),
            DropdownButtonFormField<PigStage>(
              value: _stage, // ignore: deprecated_member_use
              decoration: const InputDecoration(
                labelText: 'Life Stage',
                prefixIcon: Icon(Icons.timeline),
              ),
              items: PigStage.values
                  .map((s) => DropdownMenuItem(value: s, child: Text(s.label)))
                  .toList(),
              onChanged: (s) => setState(() => _stage = s!),
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<FeedingStatus>(
              value: _status, // ignore: deprecated_member_use
              decoration: const InputDecoration(
                labelText: 'Feeding Status',
                prefixIcon: Icon(Icons.restaurant_outlined),
              ),
              items: FeedingStatus.values
                  .map(
                    (s) => DropdownMenuItem(
                      value: s,
                      child: Text(_feedingStatusLabel(s)),
                    ),
                  )
                  .toList(),
              onChanged: (s) => setState(() => _status = s!),
            ),
            const SizedBox(height: 20),
            _sectionLabel(context, 'Cage Assignment'),
            DropdownButtonFormField<String?>(
              value: _selectedCageId, // ignore: deprecated_member_use
              decoration: const InputDecoration(
                labelText: 'Assign to Cage',
                prefixIcon: Icon(Icons.grid_view_rounded),
              ),
              items: [
                const DropdownMenuItem(value: null, child: Text('Unassigned')),
                ...cages.map(
                  (c) => DropdownMenuItem(
                    value: c.id,
                    child: Text('${c.name} (${c.occupancy}/${c.capacity})'),
                  ),
                ),
              ],
              onChanged: (v) => setState(() => _selectedCageId = v),
            ),
            const SizedBox(height: 20),
            _sectionLabel(context, 'Notes'),
            TextFormField(
              controller: _notesCtrl,
              maxLines: 3,
              decoration: const InputDecoration(
                labelText: 'Health & care notes',
                prefixIcon: Icon(Icons.notes_outlined),
                alignLabelWithHint: true,
              ),
            ),
            const SizedBox(height: 32),
            FilledButton.icon(
              onPressed: _save,
              icon: const Icon(Icons.save),
              label: Text(_isEditing ? 'Update Pig' : 'Add Pig'),
            ),
            const SizedBox(height: 24),
          ],
        ),
      ),
    );
  }

  Widget _sectionLabel(BuildContext context, String text) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Text(
        text,
        style: Theme.of(context).textTheme.titleSmall?.copyWith(
          fontWeight: FontWeight.w700,
          color: Theme.of(context).colorScheme.primary,
        ),
      ),
    );
  }

  String _feedingStatusLabel(FeedingStatus s) {
    switch (s) {
      case FeedingStatus.canEatNow:
        return 'Can Eat Now';
      case FeedingStatus.alreadyFed:
        return 'Already Fed';
      case FeedingStatus.nextFeeding:
        return 'Next Feeding Pending';
    }
  }
}
