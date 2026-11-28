import '../notifications/presentation/notification_inbox.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../app/app_theme.dart';

/// Preserves the five tab stacks and provides a raised scanner shortcut.
class MainShell extends StatelessWidget {
  final StatefulNavigationShell navigationShell;

  const MainShell({super.key, required this.navigationShell});

  @override
  Widget build(BuildContext context) {
    final scanning = GoRouterState.of(context).uri.path == '/app/pigs/scan';
    return Scaffold(
      body: navigationShell,
      floatingActionButton: const InboxButton(),
      bottomNavigationBar: SafeArea(
        top: false,
        minimum: const EdgeInsets.fromLTRB(8, 0, 8, 8),
        child: Align(
          heightFactor: 1,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 640),
            child: _BottomBar(
              selectedIndex: scanning ? null : navigationShell.currentIndex,
              scanning: scanning,
              onDestinationSelected: (index) => navigationShell.goBranch(
                index,
                initialLocation: index == navigationShell.currentIndex,
              ),
              onScan: () {
                if (!scanning) context.go('/app/pigs/scan');
              },
            ),
          ),
        ),
      ),
    );
  }
}

class _BottomBar extends StatelessWidget {
  const _BottomBar({
    required this.selectedIndex,
    required this.scanning,
    required this.onDestinationSelected,
    required this.onScan,
  });

  final int? selectedIndex;
  final bool scanning;
  final ValueChanged<int> onDestinationSelected;
  final VoidCallback onScan;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final dark = theme.brightness == Brightness.dark;
    final duration = MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : const Duration(milliseconds: 220);
    const destinations = [
      (Icons.home_rounded, 'Home'),
      (Icons.pets_rounded, 'Pigs'),
      (Icons.grid_view_rounded, 'Cages'),
      (Icons.sensors_rounded, 'Sensors'),
      (Icons.apps_rounded, 'More'),
    ];

    return SizedBox(
      height: 90,
      child: Stack(
        children: [
          Positioned(
            top: 20,
            bottom: 0,
            left: 0,
            right: 0,
            child: Material(
              color: dark ? const Color(0xFF234F32) : SwineTokens.greenDark,
              elevation: 4,
              shadowColor: const Color(0x3317492A),
              borderRadius: BorderRadius.circular(16),
              clipBehavior: Clip.antiAlias,
              child: Row(
                children: [
                  for (var index = 0; index < destinations.length; index++)
                    Expanded(
                      child: _Destination(
                        icon: destinations[index].$1,
                        label: destinations[index].$2,
                        selected: selectedIndex == index,
                        duration: duration,
                        onTap: () => onDestinationSelected(index),
                      ),
                    ),
                  const SizedBox(width: 64),
                ],
              ),
            ),
          ),
          Positioned(
            top: 0,
            right: 0,
            width: 64,
            bottom: 0,
            child: Semantics(
              button: true,
              selected: scanning,
              label: 'Scan pig QR ID',
              onTap: onScan,
              child: Tooltip(
                message: 'Scan pig QR ID',
                child: Material(
                  color: Colors.transparent,
                  child: InkWell(
                    onTap: onScan,
                    borderRadius: BorderRadius.circular(30),
                    excludeFromSemantics: true,
                    child: ExcludeSemantics(
                      child: Column(
                        children: [
                          AnimatedContainer(
                            duration: duration,
                            curve: Curves.easeInOutCubic,
                            width: 60,
                            height: 60,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: scanning
                                  ? const Color(0xFFD5F3D8)
                                  : const Color(0xFF0C3C20),
                              border: Border.all(
                                color: theme.colorScheme.surface,
                                width: 4,
                              ),
                            ),
                            child: Icon(
                              Icons.qr_code_scanner_rounded,
                              size: 29,
                              color: scanning
                                  ? SwineTokens.greenDark
                                  : Colors.white,
                            ),
                          ),
                          const SizedBox(height: 8),
                          const _BarLabel('Scan QR'),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _Destination extends StatelessWidget {
  const _Destination({
    required this.icon,
    required this.label,
    required this.selected,
    required this.duration,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final bool selected;
  final Duration duration;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      selected: selected,
      button: true,
      label: label,
      onTap: onTap,
      child: Tooltip(
        message: label,
        child: InkWell(
          onTap: onTap,
          excludeFromSemantics: true,
          child: ExcludeSemantics(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                AnimatedContainer(
                  duration: duration,
                  curve: Curves.easeInOutCubic,
                  width: 36,
                  height: 36,
                  decoration: BoxDecoration(
                    color: selected
                        ? const Color(0xFFD5F3D8)
                        : Colors.transparent,
                    shape: BoxShape.circle,
                  ),
                  child: Icon(
                    icon,
                    size: 22,
                    color: selected ? SwineTokens.greenDark : Colors.white,
                  ),
                ),
                const SizedBox(height: 4),
                _BarLabel(label),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _BarLabel extends StatelessWidget {
  const _BarLabel(this.label);

  final String label;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 2),
      child: SizedBox(
        height: 16,
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            label,
            maxLines: 1,
            style: const TextStyle(
              fontSize: 10,
              fontWeight: FontWeight.w500,
              color: Colors.white,
            ),
          ),
        ),
      ),
    );
  }
}
