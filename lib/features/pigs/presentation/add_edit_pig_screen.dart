import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../../models/pig.dart';
import '../../../features/activity/data/activity_repository.dart';
import '../../../features/cages/data/cages_repository.dart';
import '../data/pigs_repository.dart';

class AddEditPigScreen extends ConsumerStatefulWidget {
  /// Pass the stored pig ID to edit an existing pig; null means adding a new pig.
  final String? rfid;
  const AddEditPigScreen({super.key, this.rfid});

  @override
  ConsumerState<AddEditPigScreen> createState() => _AddEditPigScreenState();
}

class _AddEditPigScreenState extends ConsumerState<AddEditPigScreen> {
  final _formKey = GlobalKey<FormState>();

  late final TextEditingController _rfidCtrl;
  late final TextEditingController _nameCtrl;
  late final TextEditingController _breedCtrl;
  late final TextEditingController _ageCtrl;
  late final TextEditingController _weightCtrl;
  late final TextEditingController _notesCtrl;

  DateTime? _birthDate;
  String _healthGroup = 'automatic';
  PigStage _stage = PigStage.grower;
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

    _rfidCtrl = TextEditingController(
      text: existing?.rfid ?? _generatePigQrId(),
    );
    _nameCtrl = TextEditingController(text: existing?.name ?? '');
    _breedCtrl = TextEditingController(text: existing?.breed ?? '');
    _ageCtrl = TextEditingController(text: existing?.ageDays.toString() ?? '');
    _weightCtrl = TextEditingController(
      text: existing?.weightKg.toStringAsFixed(1) ?? '',
    );
    _notesCtrl = TextEditingController(text: existing?.notes ?? '');

    if (existing != null) {
      _birthDate = existing.birthDate;
      _stage = existing.stage;
      _healthGroup = existing.healthGroup ?? 'automatic';
      _selectedCageId = existing.cageId;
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
    super.dispose();
  }

  String _generatePigQrId() {
    final existingIds = ref
        .read(pigsNotifierProvider)
        .map((p) => p.rfid)
        .toSet();
    var timestamp = DateTime.now().millisecondsSinceEpoch;
    String id;
    do {
      id = 'PIG-${timestamp.toRadixString(36).toUpperCase()}';
      timestamp++;
    } while (existingIds.contains(id));
    return id;
  }

  bool _qrIdExists(String qrId) {
    return ref.read(pigsNotifierProvider).any((pig) => pig.rfid == qrId);
  }

  void _save() {
    if (!(_formKey.currentState?.validate() ?? false)) return;

    final notifier = ref.read(pigsNotifierProvider.notifier);
    final existing = _isEditing
        ? notifier.findByRfid(_rfidCtrl.text.trim().toUpperCase())
        : null;
    final pig =
        existing?.copyWith(
          name: _nameCtrl.text.trim(),
          breed: _breedCtrl.text.trim(),
          ageDays: int.tryParse(_ageCtrl.text) ?? 0,
          birthDate: _birthDate,
          weightKg: double.tryParse(_weightCtrl.text) ?? 0,
          stage: _stage,
          healthGroup: _healthGroup,
          cageId: _selectedCageId,
          clearCageId: _selectedCageId == null,
          notes: _notesCtrl.text.trim(),
        ) ??
        Pig(
          rfid: _rfidCtrl.text.trim().toUpperCase(),
          name: _nameCtrl.text.trim(),
          breed: _breedCtrl.text.trim(),
          ageDays: int.tryParse(_ageCtrl.text) ?? 0,
          birthDate: _birthDate,
          status: FeedingStatus.canEatNow,
          weightKg: double.tryParse(_weightCtrl.text) ?? 0,
          stage: _stage,
          healthGroup: _healthGroup,
          cageId: _selectedCageId,
          notes: _notesCtrl.text.trim(),
        );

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
              details: {'cage_id': pig.cageId, 'stage': pig.stage.name},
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
              details: {'cage_id': pig.cageId, 'stage': pig.stage.name},
            ),
      );
    }

    // Pig persistence already writes cage_id; update both cage lists locally.
    if (_selectedCageId != null) {
      ref
          .read(cagesNotifierProvider.notifier)
          .assignPig(_selectedCageId!, pig.rfid, persist: false);
    } else {
      ref
          .read(cagesNotifierProvider.notifier)
          .unassignPig(pig.rfid, persist: false);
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
    final cages = ref.watch(activeCagesProvider);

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
                labelText: 'Pig QR ID *',
                prefixIcon: Icon(Icons.qr_code_2),
                hintText: 'e.g. PIG-XXXXXXXX',
              ),
              textCapitalization: TextCapitalization.characters,
              readOnly: _isEditing,
              validator: (v) {
                final qrId = v?.trim().toUpperCase() ?? '';
                if (qrId.isEmpty) return 'QR ID is required';
                if (!_isEditing && _qrIdExists(qrId)) {
                  return 'QR ID already exists';
                }
                return null;
              },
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
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.cake_outlined),
              title: const Text('Birth date'),
              subtitle: Text(
                _birthDate?.toIso8601String().split('T').first ??
                    'Set date to enable automatic reminders',
              ),
              onTap: () async {
                final now = DateTime.now();
                final picked = await showDatePicker(
                  context: context,
                  initialDate:
                      _birthDate ??
                      DateTime(
                        now.year,
                        now.month,
                        now.day -
                            (int.tryParse(_ageCtrl.text) ?? 0).clamp(0, 36500),
                      ),
                  firstDate: DateTime(1900),
                  lastDate: now,
                );
                if (picked != null) {
                  setState(() {
                    _birthDate = picked;
                    _ageCtrl.text = DateTime.utc(now.year, now.month, now.day)
                        .difference(
                          DateTime.utc(picked.year, picked.month, picked.day),
                        )
                        .inDays
                        .toString();
                  });
                }
              },
            ),
            Row(
              children: [
                Expanded(
                  child: TextFormField(
                    controller: _ageCtrl,
                    readOnly: _birthDate != null,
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
            DropdownButtonFormField<String>(
              initialValue: _healthGroup,
              decoration: const InputDecoration(
                labelText: 'Health schedule group',
              ),
              items: const [
                DropdownMenuItem(
                  value: 'automatic',
                  child: Text('Use feeding stage'),
                ),
                DropdownMenuItem(value: 'piglets', child: Text('Piglets')),
                DropdownMenuItem(value: 'growers', child: Text('Growers')),
                DropdownMenuItem(
                  value: 'breeding',
                  child: Text('Breeding pigs'),
                ),
              ],
              onChanged: (v) => setState(() => _healthGroup = v!),
            ),
            const SizedBox(height: 16),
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
}
