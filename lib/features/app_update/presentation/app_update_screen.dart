import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../data/app_update_providers.dart';
import '../data/app_update_service.dart';

class AppUpdateScreen extends ConsumerStatefulWidget {
  const AppUpdateScreen({super.key, this.checkOnOpen = false});
  final bool checkOnOpen;
  @override
  ConsumerState<AppUpdateScreen> createState() => _AppUpdateScreenState();
}

class _AppUpdateScreenState extends ConsumerState<AppUpdateScreen> {
  @override
  void initState() {
    super.initState();
    if (widget.checkOnOpen) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) ref.read(appUpdateProvider).check(force: true);
      });
    }
  }

  void _close() {
    if (context.canPop()) {
      context.pop();
    } else {
      context.go('/app/dashboard');
    }
  }

  @override
  Widget build(BuildContext context) {
    final update = ref.watch(appUpdateProvider);
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final required = update.requiredUpdate;
    final release = update.release;
    return PopScope(
      canPop: !required,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('SwineSense Updates'),
          automaticallyImplyLeading: false,
          leading: required
              ? null
              : IconButton(
                  onPressed: _close,
                  icon: const Icon(Icons.arrow_back),
                ),
        ),
        body: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 560),
              child: ListView(
                padding: const EdgeInsets.all(20),
                children: [
                  Card(
                    color: cs.primaryContainer,
                    child: Padding(
                      padding: const EdgeInsets.all(20),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Icon(
                            update.available
                                ? Icons.system_update
                                : Icons.verified_outlined,
                            size: 44,
                            color: cs.onPrimaryContainer,
                          ),
                          const SizedBox(height: 16),
                          Text(
                            required
                                ? 'Update required'
                                : update.available
                                ? 'A new version is ready'
                                : 'Keep SwineSense up to date',
                            style: theme.textTheme.headlineSmall?.copyWith(
                              color: cs.onPrimaryContainer,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          const SizedBox(height: 8),
                          Text(
                            required
                                ? 'Install this update before continuing to use SwineSense.'
                                : 'Get the latest improvements for your farm.',
                            style: TextStyle(color: cs.onPrimaryContainer),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                  Text(
                    'Installed: ${update.installed?.label ?? 'Unavailable'}',
                  ),
                  if (release != null) ...[
                    const SizedBox(height: 8),
                    Text('Latest release: ${release.label}'),
                  ],
                  if (update.available && release != null) ...[
                    const SizedBox(height: 20),
                    Text('What’s new', style: theme.textTheme.titleMedium),
                    const SizedBox(height: 8),
                    Text(
                      release.notes.isEmpty
                          ? 'Improvements and fixes.'
                          : release.notes,
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'Download size: ${(release.size / 1048576).toStringAsFixed(1)} MB',
                    ),
                  ],
                  const SizedBox(height: 20),
                  if (update.phase == UpdatePhase.checking) ...[
                    const LinearProgressIndicator(),
                    const SizedBox(height: 8),
                    const Text('Checking for updates…'),
                  ],
                  if (update.phase == UpdatePhase.current)
                    const Text('You’re up to date.'),
                  if (update.phase == UpdatePhase.downloading) ...[
                    LinearProgressIndicator(value: update.progress),
                    const SizedBox(height: 8),
                    Text('Downloading: ${(update.progress * 100).floor()}%'),
                  ],
                  if (update.phase == UpdatePhase.installing ||
                      update.phase == UpdatePhase.awaitingInstaller)
                    const LinearProgressIndicator(),
                  if (update.message != null)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      child: Text(
                        update.message!,
                        key: const Key('update-message'),
                      ),
                    ),
                  if (update.available) ...[
                    const SizedBox(height: 12),
                    if (update.phase == UpdatePhase.permissionRequired)
                      FilledButton.icon(
                        onPressed: update.openInstallSettings,
                        icon: const Icon(Icons.settings),
                        label: const Text('Open Installation Settings'),
                      ),
                    const SizedBox(height: 8),
                    FilledButton.icon(
                      onPressed: update.busy
                          ? null
                          : update.hasDownload
                          ? update.install
                          : update.download,
                      icon: Icon(
                        update.hasDownload
                            ? Icons.install_mobile
                            : Icons.download,
                      ),
                      label: Text(
                        update.hasDownload
                            ? 'Install Update'
                            : 'Download Update',
                      ),
                    ),
                  ],
                  const SizedBox(height: 12),
                  OutlinedButton.icon(
                    onPressed: update.busy
                        ? null
                        : () => update.check(force: true),
                    icon: const Icon(Icons.refresh),
                    label: const Text('Check for Updates'),
                  ),
                  if (!required && update.available)
                    TextButton(onPressed: _close, child: const Text('Later')),
                  const SizedBox(height: 16),
                  if (update.available)
                    Text(
                      'Android will ask you to approve installation. Keep SwineSense installed to preserve your data.',
                      style: theme.textTheme.bodySmall,
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
