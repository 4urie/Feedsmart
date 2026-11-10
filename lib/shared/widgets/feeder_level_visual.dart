import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/material.dart';

/// The geometry is registered to the supplied square, 1254 px feeder artwork.
/// Its checkerboard is baked into RGB pixels: only the frame is composited,
/// and glass is painted separately so the hopper really is see-through.
class FeederLevelVisual extends StatelessWidget {
  static const asset =
      'assets/image/feeder container/Hollow Blue Smart Pet Feeder.png';
  final double? fraction;
  final double width;
  final bool offline;

  const FeederLevelVisual({
    super.key,
    required this.fraction,
    this.width = 280,
    this.offline = false,
  });

  @override
  Widget build(BuildContext context) {
    final level = !offline && fraction?.isFinite == true
        ? fraction!.clamp(0.0, 1.0).toDouble()
        : null;
    return Semantics(
      label: 'Feeder feed level',
      value: offline
          ? 'Device offline'
          : level == null
          ? 'Unavailable'
          : '${(level * 100).round()} percent',
      child: ExcludeSemantics(
        child: RepaintBoundary(
          child: SizedBox(
            width: width,
            child: AspectRatio(
              aspectRatio: 1,
              child: TweenAnimationBuilder<double>(
                tween: Tween(begin: 0, end: level ?? 0),
                duration: const Duration(milliseconds: 850),
                curve: Curves.easeInOutCubic,
                builder: (context, animatedLevel, _) => Stack(
                  fit: StackFit.expand,
                  children: [
                    CustomPaint(painter: _GlassPainter()),
                    if (level != null)
                      ClipPath(
                        clipper: const FeederHopperClipper(),
                        child: CustomPaint(
                          painter: FeederPelletsPainter(animatedLevel),
                        ),
                      ),
                    CustomPaint(painter: _GlassHighlightsPainter()),
                    ClipPath(
                      clipper: const _FeederFrameClipper(),
                      child: offline
                          ? ColorFiltered(
                              colorFilter: const ColorFilter.matrix([
                                .2126,
                                .7152,
                                .0722,
                                0,
                                0,
                                .2126,
                                .7152,
                                .0722,
                                0,
                                0,
                                .2126,
                                .7152,
                                .0722,
                                0,
                                0,
                                0,
                                0,
                                0,
                                1,
                                0,
                              ]),
                              child: Image.asset(asset, fit: BoxFit.contain),
                            )
                          : Image.asset(asset, fit: BoxFit.contain),
                    ),
                    if (offline)
                      Align(
                        alignment: const Alignment(0, .2),
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            color: Theme.of(context).colorScheme.surface,
                            shape: BoxShape.circle,
                            boxShadow: const [
                              BoxShadow(
                                color: Color(0x18000000),
                                blurRadius: 12,
                              ),
                            ],
                          ),
                          child: Padding(
                            padding: const EdgeInsets.all(14),
                            child: Icon(
                              Icons.sensors_off,
                              size: 30,
                              color: Theme.of(
                                context,
                              ).colorScheme.onSurfaceVariant,
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

Path _scaled(Path path, Size size) => path.transform(
  Float64List.fromList([
    size.width,
    0,
    0,
    0,
    0,
    size.height,
    0,
    0,
    0,
    0,
    1,
    0,
    0,
    0,
    0,
    1,
  ]),
);

Path _hopper() => Path()
  ..moveTo(.090, .266)
  ..lineTo(.246, .310)
  ..lineTo(.922, .258)
  ..lineTo(.919, .782)
  ..quadraticBezierTo(.91, .805, .878, .807)
  ..lineTo(.269, .835)
  ..quadraticBezierTo(.236, .836, .212, .818)
  ..lineTo(.094, .759)
  ..close();

Path _wifi() => Path()
  ..moveTo(.477, .292)
  ..cubicTo(.49, .256, .51, .248, .542, .247)
  ..lineTo(.630, .239)
  ..cubicTo(.665, .236, .684, .255, .684, .293)
  ..lineTo(.685, .387)
  ..cubicTo(.684, .422, .67, .435, .639, .438)
  ..lineTo(.532, .447)
  ..cubicTo(.495, .447, .475, .426, .474, .392)
  ..close();

class FeederHopperClipper extends CustomClipper<Path> {
  const FeederHopperClipper();

  @override
  Path getClip(Size size) =>
      _scaled(Path.combine(PathOperation.difference, _hopper(), _wifi()), size);

  @override
  bool shouldReclip(FeederHopperClipper oldClipper) => false;
}

class _FeederFrameClipper extends CustomClipper<Path> {
  const _FeederFrameClipper();

  @override
  Path getClip(Size size) {
    var frame = Path()
      ..moveTo(.071, .118)
      ..quadraticBezierTo(.071, .088, .136, .080)
      ..lineTo(.689, .033)
      ..quadraticBezierTo(.735, .026, .777, .050)
      ..lineTo(.914, .132)
      ..quadraticBezierTo(.945, .151, .945, .184)
      ..lineTo(.944, .229)
      ..quadraticBezierTo(.942, .250, .918, .255)
      ..lineTo(.258, .308)
      ..quadraticBezierTo(.23, .31, .205, .291)
      ..lineTo(.073, .202)
      ..close();
    final opening = Path()
      ..moveTo(.197, .147)
      ..lineTo(.682, .102)
      ..quadraticBezierTo(.725, .098, .758, .121)
      ..lineTo(.840, .153)
      ..lineTo(.290, .195)
      ..quadraticBezierTo(.264, .198, .241, .181)
      ..close();
    frame = Path.combine(PathOperation.difference, frame, opening);
    final base = Path()
      ..moveTo(.075, .763)
      ..lineTo(.208, .827)
      ..quadraticBezierTo(.238, .847, .277, .844)
      ..lineTo(.513, .828)
      ..lineTo(.522, .797)
      ..quadraticBezierTo(.529, .768, .563, .765)
      ..lineTo(.623, .762)
      ..quadraticBezierTo(.658, .762, .667, .791)
      ..lineTo(.675, .810)
      ..lineTo(.916, .790)
      ..lineTo(.939, .779)
      ..lineTo(.938, .853)
      ..lineTo(.919, .867)
      ..lineTo(.916, .910)
      ..quadraticBezierTo(.914, .938, .882, .940)
      ..lineTo(.842, .929)
      ..lineTo(.807, .876)
      ..lineTo(.332, .914)
      ..lineTo(.326, .944)
      ..quadraticBezierTo(.318, .972, .275, .967)
      ..lineTo(.221, .959)
      ..lineTo(.201, .907)
      ..lineTo(.127, .889)
      ..quadraticBezierTo(.103, .887, .096, .865)
      ..lineTo(.075, .821)
      ..close();
    frame = Path.combine(PathOperation.union, frame, base);
    frame = Path.combine(PathOperation.union, frame, _wifi());
    // Retain the solid side latch; glass reflections are drawn separately.
    final latch = Path()
      ..addRRect(
        RRect.fromRectAndRadius(
          const Rect.fromLTRB(.100, .199, .164, .316),
          const Radius.circular(.02),
        ),
      );
    return _scaled(Path.combine(PathOperation.union, frame, latch), size);
  }

  @override
  bool shouldReclip(_FeederFrameClipper oldClipper) => false;
}

class _GlassPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.width, size.height);
    canvas.drawPath(
      _hopper(),
      Paint()
        ..shader = const LinearGradient(
          colors: [Color(0x162DA5F5), Color(0x07FFFFFF), Color(0x222DA5F5)],
          stops: [0, .65, 1],
        ).createShader(const Rect.fromLTWH(0, 0, 1, 1)),
    );
    final edge = Paint()
      ..color = const Color(0x775AB9F4)
      ..style = PaintingStyle.stroke
      ..strokeWidth = .004;
    canvas.drawPath(_hopper(), edge);
    canvas.restore();
  }

  @override
  bool shouldRepaint(_GlassPainter oldDelegate) => false;
}

class _GlassHighlightsPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.width, size.height);
    canvas.clipPath(_hopper());
    final highlight = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = .012
      ..color = const Color(0x88FFFFFF);
    canvas.drawPath(
      Path()
        ..moveTo(.112, .29)
        ..lineTo(.112, .75),
      highlight,
    );
    canvas.drawPath(
      Path()
        ..moveTo(.244, .317)
        ..lineTo(.244, .823),
      highlight,
    );
    canvas.drawPath(
      Path()
        ..moveTo(.905, .28)
        ..lineTo(.905, .787),
      highlight,
    );
    highlight.strokeWidth = .003;
    canvas.drawPath(
      Path()
        ..moveTo(.095, .293)
        ..lineTo(.255, .364)
        ..lineTo(.921, .316),
      highlight,
    );
    canvas.drawPath(
      Path()
        ..moveTo(.098, .75)
        ..lineTo(.255, .813)
        ..quadraticBezierTo(.61, .754, .916, .779),
      highlight,
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(_GlassHighlightsPainter oldDelegate) => false;
}

class FeederPelletsPainter extends CustomPainter {
  final double fraction;
  FeederPelletsPainter(this.fraction);

  // Fixed positions prevent texture flicker when an animated level changes.
  static final _pellets = List.generate(1700, (i) {
    final random = math.Random(i * 7919);
    return (
      x: .09 + random.nextDouble() * .84,
      y: .21 + random.nextDouble() * .63,
      width: .006 + random.nextDouble() * .008,
      angle: random.nextDouble() * math.pi,
      shade: random.nextInt(4),
    );
  });
  static const _colors = [
    Color(0xFFD5A05E),
    Color(0xFFB77A3C),
    Color(0xFF9E642F),
    Color(0xFFE1B67B),
  ];

  @override
  void paint(Canvas canvas, Size size) {
    if (fraction <= 0) return;
    final level = fraction.clamp(0.0, 1.0);
    final rearY = .756 - .51 * level;
    final leftY = .828 - .51 * level;
    final rightY = .790 - .51 * level;
    final surface = Path()
      ..moveTo(.094, rearY)
      ..lineTo(.758, rearY - .038)
      ..lineTo(.920, rightY)
      ..quadraticBezierTo(.60, (leftY + rightY) / 2 - .008, .255, leftY)
      ..close();
    final volume = Path()
      ..moveTo(.094, rearY)
      ..lineTo(.758, rearY - .038)
      ..lineTo(.920, rightY)
      ..lineTo(.920, .80)
      ..lineTo(.255, .84)
      ..lineTo(.094, .76)
      ..close();
    canvas.save();
    canvas.scale(size.width, size.height);
    canvas.clipPath(volume);
    canvas.drawRect(
      const Rect.fromLTWH(0, 0, 1, 1),
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFFC58B48), Color(0xFF96602E), Color(0xFF754723)],
        ).createShader(const Rect.fromLTWH(.09, .25, .84, .60)),
    );
    canvas.drawPath(surface, Paint()..color = const Color(0xFFD6A362));
    final pelletPaint = Paint();
    for (final pellet in _pellets) {
      canvas.save();
      canvas.translate(pellet.x, pellet.y);
      canvas.rotate(pellet.angle);
      pelletPaint.color = _colors[pellet.shade];
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromCenter(
            center: Offset.zero,
            width: pellet.width,
            height: .0045,
          ),
          const Radius.circular(.002),
        ),
        pelletPaint,
      );
      canvas.restore();
    }
    // Side-face shading gives the fill depth without extending past the hopper.
    canvas.drawPath(
      Path()
        ..moveTo(.094, rearY)
        ..lineTo(.255, leftY)
        ..lineTo(.255, .84)
        ..lineTo(.094, .76)
        ..close(),
      Paint()..color = const Color(0x22603B1B),
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(FeederPelletsPainter oldDelegate) =>
      fraction != oldDelegate.fraction;
}
