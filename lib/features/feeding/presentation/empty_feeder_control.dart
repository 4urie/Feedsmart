import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/feeder_repository.dart';

final _emptyStatus = StreamProvider.autoDispose
    .family<Map<String, dynamic>?, String>((ref, deviceId) {
      final repository = ref.watch(feederRepositoryProvider);
      if (repository == null) return const Stream.empty();
      final output = StreamController<Map<String, dynamic>?>();
      var fetching = false;
      Future<void> refresh() async {
        if (fetching || output.isClosed) return;
        fetching = true;
        try {
          final status = await repository.emptyStatus(deviceId);
          if (!output.isClosed) output.add(status);
        } catch (error, stack) {
          if (!output.isClosed) output.addError(error, stack);
        } finally {
          fetching = false;
        }
      }

      final timer = Timer.periodic(
        const Duration(seconds: 1),
        (_) => unawaited(refresh()),
      );
      ref.onDispose(() {
        timer.cancel();
        unawaited(output.close());
      });
      unawaited(refresh());
      return output.stream;
    });

class EmptyFeederControl extends ConsumerStatefulWidget {
  const EmptyFeederControl({
    super.key,
    required this.cageId,
    required this.deviceId,
    required this.ready,
  });

  final String cageId;
  final String deviceId;
  final bool ready;

  @override
  ConsumerState<EmptyFeederControl> createState() => _EmptyFeederControlState();
}

class _EmptyFeederControlState extends ConsumerState<EmptyFeederControl> {
  bool _starting = false;
  bool _stopping = false;
  String? _error;

  Future<void> _confirmStart() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Empty this feeder?'),
        content: const Text(
          'Put a container under the outlet and keep hands clear. The motor will run forward for up to 3 seconds.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Start Emptying'),
          ),
        ],
      ),
    );
    if (confirmed == true && mounted && widget.ready) await _request(true);
  }

  Future<void> _request(bool start) async {
    final repository = ref.read(feederRepositoryProvider);
    if (repository == null) return;
    setState(() {
      if (start) {
        _starting = true;
      } else {
        _stopping = true;
      }
      _error = null;
    });
    try {
      await repository.requestEmpty(widget.cageId, widget.deviceId, start);
    } catch (_) {
      if (mounted) {
        setState(
          () => _error =
              'Could not confirm the request. Check the feeder status.',
        );
      }
    } finally {
      if (mounted) {
        ref.invalidate(_emptyStatus(widget.deviceId));
        setState(() {
          if (start) {
            _starting = false;
          } else {
            _stopping = false;
          }
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final status = ref.watch(_emptyStatus(widget.deviceId));
    final data = status.valueOrNull;
    final state = data?['state'];
    final seconds = (data?['seconds'] as num?)?.toInt() ?? 0;
    final active =
        state == 'started' || state == 'queued' || state == 'stopping';
    final message = status.hasError
        ? 'Empty Feeder status unavailable.'
        : switch (state) {
            'queued' => 'Waiting for the feeder.',
            'started' =>
              seconds > 0
                  ? '$seconds s left'
                  : 'Waiting for the feeder to confirm stop.',
            'stopping' => 'Stop requested.',
            'finished' => 'Maintenance run ended.',
            'expired' => 'Maintenance request expired. Check the feeder.',
            _ =>
              'Disable feeding first. The motor runs forward for up to 3 seconds.',
          };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SizedBox(height: 12),
        Text(message),
        if (_error != null) Text(_error!),
        Wrap(
          spacing: 8,
          children: [
            TextButton(
              onPressed:
                  widget.ready &&
                      !status.isLoading &&
                      !status.hasError &&
                      !active &&
                      !_starting &&
                      !_stopping
                  ? _confirmStart
                  : null,
              child: const Text('Empty Feeder'),
            ),
            if (active ||
                _starting ||
                _stopping ||
                _error != null ||
                status.hasError)
              TextButton(
                onPressed: _stopping || _starting
                    ? null
                    : () => _request(false),
                child: const Text('Stop Emptying'),
              ),
          ],
        ),
      ],
    );
  }
}
