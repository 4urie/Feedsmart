import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:qr_flutter/qr_flutter.dart';

import 'pig_qr_id.dart';

/// Creates a high-resolution, black-on-white label suitable for printing.
Future<Uint8List> createPigQrLabel(String qrId) async {
  const width = 1200.0;
  final idText = TextPainter(
    text: TextSpan(
      text: qrId,
      style: const TextStyle(
        color: Colors.black,
        fontFamily: 'Poppins',
        fontSize: 48,
        fontWeight: FontWeight.bold,
      ),
    ),
    textAlign: TextAlign.center,
    textDirection: TextDirection.ltr,
  )..layout(maxWidth: 1040);

  final height = (1255 + idText.height).ceil();
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder);
  canvas.drawRect(
    Rect.fromLTWH(0, 0, width, height.toDouble()),
    Paint()..color = Colors.white,
  );

  void drawCentered(String text, double top, TextStyle style) {
    final painter = TextPainter(
      text: TextSpan(text: text, style: style),
      textDirection: TextDirection.ltr,
    )..layout(maxWidth: width - 100);
    painter.paint(canvas, Offset((width - painter.width) / 2, top));
    painter.dispose();
  }

  drawCentered(
    'SwineSense',
    48,
    const TextStyle(
      color: Color(0xFF176929),
      fontFamily: 'Poppins',
      fontSize: 52,
      fontWeight: FontWeight.bold,
    ),
  );
  canvas.save();
  // Leave a generous white quiet zone on all sides for reliable scanning.
  canvas.translate(250, 270);
  final qr = QrPainter(
    data: pigQrPayload(qrId),
    version: QrVersions.auto,
    gapless: true,
  );
  qr.paint(canvas, const Size.square(700));
  canvas.restore();
  drawCentered(
    'PIG QR ID',
    1120,
    const TextStyle(color: Colors.black54, fontFamily: 'Poppins', fontSize: 32),
  );
  idText.paint(canvas, Offset((width - idText.width) / 2, 1175));
  idText.dispose();

  final picture = recorder.endRecording();
  try {
    final image = await picture.toImage(width.toInt(), height);
    try {
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      if (bytes == null) throw StateError('Could not encode the QR label.');
      return bytes.buffer.asUint8List(bytes.offsetInBytes, bytes.lengthInBytes);
    } finally {
      image.dispose();
    }
  } finally {
    picture.dispose();
  }
}
