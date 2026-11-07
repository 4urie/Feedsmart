import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../app/app_router.dart';
import '../data/app_update_providers.dart';

class AppUpdateRuntime extends ConsumerStatefulWidget {
  const AppUpdateRuntime({super.key, required this.child});
  final Widget child;
  @override
  ConsumerState<AppUpdateRuntime> createState() => _AppUpdateRuntimeState();
}

class _AppUpdateRuntimeState extends ConsumerState<AppUpdateRuntime>
    with WidgetsBindingObserver {
  Timer? _timer;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) return;
      final service = ref.read(appUpdateProvider);
      await service.check();
      if (!mounted || !service.available || service.requiredUpdate) return;
      final router = ref.read(appRouterProvider);
      if (router.routeInformationProvider.value.uri.path != '/update') {
        unawaited(router.push('/update'));
      }
    });
    _timer = Timer.periodic(const Duration(seconds: 2), (_) {
      if (mounted) {
        unawaited(ref.read(appUpdateProvider).refreshInstallationStatus());
      }
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      unawaited(ref.read(appUpdateProvider).refreshInstallationStatus());
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
