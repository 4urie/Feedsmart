import 'package:flutter/material.dart';
import '../../iot/iot_providers.dart';

class WaterTankCard extends StatelessWidget {
  const WaterTankCard({
    super.key,
    required this.level,
    required this.demo,
    this.loading = false,
    this.message = SharedWaterMessage.noReading,
  });

  final double? level;
  final bool demo;
  final bool loading;
  final SharedWaterMessage message;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final value = level != null && level!.isFinite
        ? level!.clamp(0.0, 100.0).toDouble()
        : null;
    final low = value != null && value < 25;
    final waterColor = low ? const Color(0xFFD58027) : const Color(0xFF1684B5);
    final status = value == null
        ? (loading ? 'Checking...' : message.title)
        : low
        ? 'Low level'
        : 'Normal';

    return Card(
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(9),
                  decoration: BoxDecoration(
                    color: waterColor.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Icon(
                    Icons.water_drop_rounded,
                    color: waterColor,
                    size: 20,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Shared water',
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      Text(
                        'One container for all cages',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: cs.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 20),
            Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                RepaintBoundary(
                  child: _TankGauge(
                    value: value,
                    color: waterColor,
                    message: message,
                  ),
                ),
                const SizedBox(width: 22),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'WATER LEVEL',
                        style: theme.textTheme.labelSmall?.copyWith(
                          letterSpacing: 1.1,
                          color: cs.onSurfaceVariant,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        value == null
                            ? (loading ? 'Checking...' : message.title)
                            : '${value.toStringAsFixed(0)}%',
                        style: theme.textTheme.headlineMedium?.copyWith(
                          fontWeight: FontWeight.w800,
                          color: cs.onSurface,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        value == null
                            ? (loading ? 'Checking sensor' : message.guidance)
                            : 'Estimated ${(value * 0.6).toStringAsFixed(1)} / 60 L',
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: cs.onSurfaceVariant,
                        ),
                      ),
                      const SizedBox(height: 12),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 5,
                        ),
                        decoration: BoxDecoration(
                          color:
                              (value == null ? cs.onSurfaceVariant : waterColor)
                                  .withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(20),
                        ),
                        child: Text(
                          status,
                          style: theme.textTheme.labelMedium?.copyWith(
                            color: value == null
                                ? cs.onSurfaceVariant
                                : waterColor,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _TankGauge extends StatelessWidget {
  const _TankGauge({
    required this.value,
    required this.color,
    required this.message,
  });

  final double? value;
  final Color color;
  final SharedWaterMessage message;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: value == null
          ? message.title
          : 'Water tank ${value!.toStringAsFixed(0)} percent full',
      child: SizedBox(
        width: 110,
        child: AspectRatio(
          aspectRatio: 1,
          child: ClipRect(
            child: Stack(
              fit: StackFit.expand,
              children: [
                const ColoredBox(color: Colors.white),
                if (value != null)
                  ClipPath(
                    clipper: _DrumInterior(),
                    child: TweenAnimationBuilder<double>(
                      key: const ValueKey('water-fill'),
                      tween: Tween<double>(end: value! / 100),
                      duration: const Duration(milliseconds: 900),
                      curve: Curves.easeInOut,
                      builder: (context, fill, child) => Align(
                        alignment: Alignment.bottomCenter,
                        child: FractionallySizedBox(
                          widthFactor: 1,
                          heightFactor: 0.84 * fill,
                          child: const DecoratedBox(
                            decoration: BoxDecoration(
                              gradient: LinearGradient(
                                begin: Alignment.topCenter,
                                end: Alignment.bottomCenter,
                                colors: [Color(0xff40c1ed), Color(0xff0066b0)],
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                Opacity(
                  opacity: value == null ? 1 : 0.68,
                  child: Image.asset(
                    'assets/image/water container/Transparent Blue Drum with Black Lid.png',
                    fit: BoxFit.contain,
                    cacheWidth: (110 * MediaQuery.devicePixelRatioOf(context))
                        .ceil(),
                  ),
                ),
                if (value == null)
                  Center(
                    child: Icon(
                      Icons.sensors_off,
                      size: 26,
                      color: Colors.blueGrey.shade800,
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _DrumInterior extends CustomClipper<Path> {
  @override
  Path getClip(Size size) => Path()
    ..moveTo(size.width * .215, size.height * .14)
    ..quadraticBezierTo(
      size.width * .155,
      size.height * .23,
      size.width * .16,
      size.height * .38,
    )
    ..lineTo(size.width * .16, size.height * .65)
    ..quadraticBezierTo(
      size.width * .17,
      size.height * .83,
      size.width * .26,
      size.height * .94,
    )
    ..quadraticBezierTo(
      size.width * .5,
      size.height * .995,
      size.width * .68,
      size.height * .94,
    )
    ..quadraticBezierTo(
      size.width * .76,
      size.height * .86,
      size.width * .76,
      size.height * .65,
    )
    ..lineTo(size.width * .76, size.height * .38)
    ..quadraticBezierTo(
      size.width * .75,
      size.height * .23,
      size.width * .70,
      size.height * .14,
    )
    ..close();

  @override
  bool shouldReclip(covariant CustomClipper<Path> oldClipper) => false;
}
