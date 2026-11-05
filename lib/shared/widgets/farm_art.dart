import 'package:flutter/material.dart';

/// Artwork extracted from the supplied SwineSense branding infographic.
enum FarmAsset {
  primaryLogo,
  horizontalLogo,
  appIcon,
  circleLogo,
  pig,
  cage,
  feeder,
  waterContainer,
  temperatureMonitor,
  feed,
  schedule,
  analytics,
  notifications,
  wifi,
  settings,
  users,
  reports,
  water,
  temperature;

  static const sheet = 'assets/image/SwineSense IoT Branding Infographic.png';
}

class FarmArt extends StatelessWidget {
  const FarmArt(
    this.asset, {
    super.key,
    this.width = 64,
    this.height = 64,
    this.semanticLabel,
  });
  final FarmAsset asset;
  final double width;
  final double height;
  final String? semanticLabel;

  @override
  Widget build(BuildContext context) => Image.asset(
    'assets/image/swinesense/${asset.name}.png',
    width: width,
    height: height,
    cacheWidth: (width * MediaQuery.devicePixelRatioOf(context)).ceil(),
    fit: BoxFit.contain,
    semanticLabel: semanticLabel,
    excludeFromSemantics: semanticLabel == null,
  );
}

/// Category artwork only: status and action icons retain their original colors.
class FarmCategoryIcon extends StatelessWidget {
  const FarmCategoryIcon(this.icon, {super.key, this.size = 32, this.color});
  final IconData icon;
  final double size;
  final Color? color;

  static FarmAsset? assetFor(IconData icon) => switch (icon) {
    Icons.pets => FarmAsset.pig,
    Icons.grid_view_rounded => FarmAsset.cage,
    Icons.grass_rounded => FarmAsset.feed,
    Icons.water_drop_outlined => FarmAsset.water,
    Icons.thermostat => FarmAsset.temperature,
    Icons.bar_chart_rounded => FarmAsset.analytics,
    Icons.notifications_outlined => FarmAsset.notifications,
    Icons.history => FarmAsset.reports,
    Icons.admin_panel_settings_outlined => FarmAsset.analytics,
    Icons.manage_accounts_outlined => FarmAsset.users,
    Icons.settings_outlined => FarmAsset.settings,
    Icons.wifi => FarmAsset.wifi,
    Icons.schedule => FarmAsset.schedule,
    _ => null,
  };

  @override
  Widget build(BuildContext context) {
    final asset = assetFor(icon);
    return asset == null
        ? Icon(icon, color: color, size: size)
        : FarmArt(asset, width: size, height: size);
  }
}
