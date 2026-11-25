import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/supabase_config.dart';
import '../../feeding/domain/feeder_target.dart';

class LoadCellCalibrationDialog extends StatefulWidget {
  const LoadCellCalibrationDialog({super.key, required this.target});

  final FeederTarget target;

  @override
  State<LoadCellCalibrationDialog> createState() =>
      _LoadCellCalibrationDialogState();
}

class _LoadCellCalibrationDialogState extends State<LoadCellCalibrationDialog> {
  final _grams = TextEditingController();
  bool _tared = false;
  bool _busy = false;
  String? _message;

  @override
  void dispose() {
    _grams.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final grams = _tared ? int.tryParse(_grams.text.trim()) : null;
    if (_tared && (grams == null || grams < 100 || grams > 9000)) {
      setState(() => _message = 'Enter a reference weight from 100 to 9000 g.');
      return;
    }
    final client = SupabaseConfig.client;
    if (client == null) return;
    setState(() {
      _busy = true;
      _message = null;
    });
    try {
      final id = await client.rpc(
        'request_feeder_scale',
        params: {'p_device_id': widget.target.deviceId, 'p_grams': grams},
      );
      final elapsed = Stopwatch()..start();
      while (mounted && elapsed.elapsed < const Duration(seconds: 55)) {
        final result = await client
            .from('feeder_scale_requests')
            .select('status')
            .eq('id', id)
            .single();
        if (!mounted) return;
        if (result['status'] == 'done') {
          if (_tared) {
            final messenger = ScaffoldMessenger.of(context);
            Navigator.of(context).pop();
            messenger.showSnackBar(
              const SnackBar(content: Text('Load cell calibration saved.')),
            );
          } else {
            setState(() => _tared = true);
          }
          return;
        }
        if (result['status'] == 'failed') {
          setState(() => _message = 'The feeder could not save this step.');
          return;
        }
        await Future<void>.delayed(const Duration(seconds: 2));
      }
      if (mounted) {
        setState(() => _message = 'No confirmation received from the feeder.');
      }
    } on PostgrestException catch (error) {
      if (mounted) setState(() => _message = error.message);
    } catch (_) {
      if (mounted) setState(() => _message = 'Could not contact the feeder.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text('Calibrate ${widget.target.label} load cell'),
      scrollable: true,
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            _tared
                ? 'Place a known weight in the hopper and enter its weight in grams.'
                : widget.target.number == 1
                ? 'Disable app feeding and empty the hopper. When the scale is still, tap Tare empty hopper.'
                : 'Stop dispensing and empty the hopper. When the scale is still, tap Tare empty hopper.',
          ),
          if (_tared)
            TextField(
              controller: _grams,
              enabled: !_busy,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(
                labelText: 'Reference weight (g)',
              ),
            ),
          if (_busy) const LinearProgressIndicator(),
          if (_message != null) Text(_message!),
        ],
      ),
      actions: [
        TextButton(
          onPressed: _busy ? null : () => Navigator.of(context).pop(),
          child: const Text('Close'),
        ),
        FilledButton(
          onPressed: _busy ? null : _submit,
          child: Text(_tared ? 'Save calibration' : 'Tare empty hopper'),
        ),
      ],
    );
  }
}
