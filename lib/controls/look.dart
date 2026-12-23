import 'dart:math' as math;

import 'package:flutter/material.dart';

/// The picture is composed on this canvas and scaled as one piece.
const stageSize = Size(390, 480);

/// Variable type shared by the latch controls.
TextStyle mona(
  double size, {
  double weight = 500,
  double width = 108,
  double spacing = 0,
  double? height,
  Color? color,
  bool tabular = false,
}) => TextStyle(
  fontFamily: 'Mona Sans',
  fontSize: size,
  height: height,
  letterSpacing: spacing,
  color: color,
  fontWeight: FontWeight.values[(weight / 100).round().clamp(1, 9) - 1],
  fontVariations: [FontVariation('wght', weight), FontVariation('wdth', width)],
  fontFeatures: tabular ? const [FontFeature.tabularFigures()] : null,
);

/// Charging bolt, drawn to sit on the text baseline.
class Bolt extends CustomPainter {
  const Bolt(this.color);
  final Color color;
  @override
  void paint(Canvas canvas, Size size) {
    final s = math.min(size.width / 7, size.height / 12);
    canvas.scale(s);
    canvas.drawPath(
      Path()
        ..moveTo(4.6, 0)
        ..lineTo(0, 6.8)
        ..lineTo(3.1, 6.8)
        ..lineTo(2.3, 12)
        ..lineTo(7, 5)
        ..lineTo(3.9, 5)
        ..close(),
      Paint()..color = color,
    );
  }

  @override
  bool shouldRepaint(Bolt old) => old.color != color;
}
