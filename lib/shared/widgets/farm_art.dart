import 'package:flutter/material.dart';

/// Named regions of the original 1536 × 1024 illustration sheet.
/// Coordinates exclude the sheet's printed captions.
enum FarmAsset {
  primaryLogo(Rect.fromLTWH(20, 10, 505, 352)),
  horizontalLogo(Rect.fromLTWH(545, 110, 542, 222)),
  appIcon(Rect.fromLTWH(1110, 123, 211, 210)),
  circleLogo(Rect.fromLTWH(1332, 131, 196, 201)),
  pig(Rect.fromLTWH(12, 432, 310, 326)),
  cage(Rect.fromLTWH(325, 423, 365, 337)),
  feeder(Rect.fromLTWH(628, 412, 380, 354)),
  waterContainer(Rect.fromLTWH(1010, 410, 330, 360)),
  temperatureMonitor(Rect.fromLTWH(1354, 515, 169, 242)),
  feed(Rect.fromLTWH(27, 830, 134, 128)),
  schedule(Rect.fromLTWH(192, 833, 118, 126)),
  analytics(Rect.fromLTWH(334, 840, 120, 117)),
  notifications(Rect.fromLTWH(485, 833, 114, 123)),
  wifi(Rect.fromLTWH(626, 840, 133, 114)),
  settings(Rect.fromLTWH(800, 840, 108, 116)),
  users(Rect.fromLTWH(949, 845, 129, 110)),
  reports(Rect.fromLTWH(1112, 836, 105, 122)),
  water(Rect.fromLTWH(1258, 837, 100, 123)),
  temperature(Rect.fromLTWH(1414, 829, 83, 132));

  const FarmAsset(this.region);
  final Rect region;
  static const sheet = 'assets/image/FeedSmart Swine Farm Asset Sheet.png';
}

/// Displays artwork from one shared, cached image without duplicating assets.
/// The white tile preserves the supplied artwork in both light and dark themes.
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
  Widget build(BuildContext context) {
    final region = asset.region;
    return Semantics(
      label: semanticLabel,
      image: semanticLabel != null,
      excludeSemantics: true,
      child: SizedBox(
        width: width,
        height: height,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(12),
          child: ColoredBox(
            color: Colors.white,
            child: Padding(
              padding: const EdgeInsets.all(4),
              child: FittedBox(
                fit: BoxFit.contain,
                child: SizedBox(
                  width: region.width,
                  height: region.height,
                  child: ClipPath(
                    clipper: _FarmRegionClipper(asset),
                    child: Stack(
                      children: [
                        Positioned(
                          left: -region.left,
                          top: -region.top,
                          width: 1536,
                          height: 1024,
                          child: Image.asset(
                            FarmAsset.sheet,
                            fit: BoxFit.fill,
                            excludeFromSemantics: true,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The cage and feeder touch on the sheet; follow their boundary so neighboring
/// artwork does not appear inside the other illustration's tile.
class _FarmRegionClipper extends CustomClipper<Path> {
  const _FarmRegionClipper(this.asset);
  final FarmAsset asset;

  @override
  Path getClip(Size size) {
    final points = switch (asset) {
      FarmAsset.cage => const [
        Offset(325, 423),
        Offset(690, 423),
        Offset(690, 605),
        Offset(675, 628),
        Offset(651, 655),
        Offset(625, 715),
        Offset(625, 760),
        Offset(325, 760),
      ],
      FarmAsset.feeder => const [
        Offset(712, 412),
        Offset(915, 412),
        Offset(915, 582),
        Offset(980, 620),
        Offset(1008, 643),
        Offset(1008, 766),
        Offset(628, 766),
        Offset(628, 710),
        Offset(655, 665),
        Offset(685, 632),
        Offset(712, 590),
      ],
      _ => null,
    };
    if (points == null) return Path()..addRect(Offset.zero & size);
    return Path()..addPolygon([
      for (final point in points) point - asset.region.topLeft,
    ], true);
  }

  @override
  bool shouldReclip(_FarmRegionClipper oldClipper) => oldClipper.asset != asset;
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
