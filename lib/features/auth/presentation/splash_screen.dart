import 'package:feedsmart/shared/widgets/farm_art.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'auth_providers.dart';

/// Splash screen shown on cold start while the session is being restored.
///
/// GoRouter sends unauthenticated users to [LoginScreen] as soon as
/// [authNotifierProvider] leaves loading (see [app_router.dart] redirect).
class SplashScreen extends ConsumerWidget {
  const SplashScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final cs = Theme.of(context).colorScheme;
    return Scaffold(
      backgroundColor: cs.primary,
      body: SafeArea(
        child: Center(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const FarmArt(
                FarmAsset.primaryLogo,
                width: 280,
                height: 200,
                semanticLabel: 'SwineSense logo',
              ),
              const SizedBox(height: 28),
              Text(
                'SwineSense',
                style: TextStyle(
                  fontSize: 40,
                  fontWeight: FontWeight.w900,
                  color: cs.onPrimary,
                  letterSpacing: -0.5,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                'Smart Pig Farm Monitor',
                style: TextStyle(
                  fontSize: 16,
                  color: cs.onPrimary.withValues(alpha: 0.75),
                  fontWeight: FontWeight.w400,
                ),
              ),
              const SizedBox(height: 56),
              SizedBox(
                width: 36,
                height: 36,
                child: CircularProgressIndicator(
                  color: cs.onPrimary,
                  strokeWidth: 3,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
