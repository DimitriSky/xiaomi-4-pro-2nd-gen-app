import 'dart:math' as math;

import 'package:flutter/material.dart';

const lime = Color(0xffc6fa63),
    ink = Color(0xff101412),
    muted = Color(0xffa7b0a9),
    paper = Color(0xfff4f6f3);
const panel = Color(0xff1a201d);

class Emblem extends CustomPainter {
  const Emblem();
  @override
  void paint(Canvas c, Size s) {
    c.scale(s.width / 100, s.height / 100);
    c.drawRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTWH(0, 0, 100, 100),
        const Radius.circular(29),
      ),
      Paint()..color = lime,
    );
    final p = Paint()
      ..color = ink
      ..strokeWidth = 9
      ..strokeCap = StrokeCap.round
      ..style = PaintingStyle.stroke;
    c.drawCircle(const Offset(26, 67), 10, p);
    c.drawCircle(const Offset(76, 67), 10, p);
    c.drawPath(
      Path()
        ..moveTo(26, 67)
        ..lineTo(51, 67)
        ..lineTo(68, 47)
        ..lineTo(59, 25)
        ..lineTo(46, 25)
        ..moveTo(68, 47)
        ..lineTo(76, 67),
      p,
    );
    p
      ..strokeWidth = 6
      ..color = ink;
    c.drawLine(const Offset(18, 45), const Offset(43, 45), p);
    c.drawLine(const Offset(29, 34), const Offset(40, 34), p);
  }

  @override
  bool shouldRepaint(Emblem oldDelegate) => false;
}

String odometerDigits(double km) {
  final tenths = (km * 10).round();
  return '${tenths ~/ 10}${tenths % 10}';
}

class ScooterArt extends CustomPainter {
  final bool active;
  final int? battery;
  final double? range, total;
  final double reveal;
  final bool charging;
  const ScooterArt({
    this.active = true,
    this.battery,
    this.range,
    this.total,
    this.reveal = 1,
    this.charging = false,
  });
  @override
  void paint(Canvas c, Size s) {
    final scale = math.min(s.width / 360, s.height / 226);
    c.translate((s.width - scale * 360) / 2, (s.height - scale * 226) / 2);
    c.scale(scale);
    final accent = active ? lime : const Color(0xffbcd6ff);
    const rubber = Color(0xff101412),
        steel = Color(0xff7e8a84),
        edge = Color(0xffc4ccc6),
        frame = Color(0xff39413f);
    void path(Path path, Color color, double w) {
      c.drawPath(
        path,
        Paint()
          ..color = color
          ..style = PaintingStyle.stroke
          ..strokeWidth = w
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round,
      );
    }

    void line(double a, double b, double x, double y, Color col, double w) =>
        path(
          Path()
            ..moveTo(a, b)
            ..lineTo(x, y),
          col,
          w,
        );
    void circle(double x, double y, double r, Color color, [double? width]) {
      c.drawCircle(
        Offset(x, y),
        r,
        Paint()
          ..color = color
          ..style = width == null ? PaintingStyle.fill : PaintingStyle.stroke
          ..strokeWidth = width ?? 1,
      );
    }

    const halo = Offset(183, 130);
    c.drawCircle(
      halo,
      118,
      Paint()
        ..shader = RadialGradient(
          colors: [accent.withValues(alpha: .13), accent.withValues(alpha: 0)],
        ).createShader(Rect.fromCircle(center: halo, radius: 118)),
    );
    for (final r in [62.0, 89.0, 116.0]) {
      c.drawArc(
        Rect.fromCircle(center: halo, radius: r),
        math.pi * .9,
        math.pi * 1.2,
        false,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = .8
          ..color = accent.withValues(alpha: .15),
      );
    }
    for (var i = 0; i <= 48; i++) {
      final angle = math.pi * (.92 + 1.16 * i / 48);
      final p = Offset.fromDirection(angle);
      c.drawLine(
        halo + p * 116,
        halo + p * (i % 4 == 0 ? 123 : 119),
        Paint()
          ..color = accent.withValues(alpha: i % 4 == 0 ? 0.45 : 0.20)
          ..strokeWidth = 1,
      );
    }
    if (battery != null || range != null || total != null) {
      _gauge(c, halo, accent);
    }
    c.drawOval(
      const Rect.fromLTWH(29, 196, 303, 12),
      Paint()
        ..color = Colors.black54
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 6),
    );
    line(18, 200, 342, 200, steel.withValues(alpha: .34), 1);
    for (final x in [74.0, 286.0]) {
      circle(x, 173, 27, rubber);
      circle(x, 173, 26, steel, 1.1);
      circle(x, 173, 20, frame, 1.5);
      circle(x, 173, 17, accent, 1.6);
      circle(x, 173, 14, frame);
      for (int i = 0; i < 12; i++) {
        final a = math.pi * i / 6;
        circle(x + math.cos(a) * 11, 173 + math.sin(a) * 11, 1.1, steel);
      }
      circle(x, 173, 7, rubber);
      circle(x, 173, 3, edge);
    }
    final rear = Path()
      ..moveTo(46, 158)
      ..cubicTo(62, 131, 96, 137, 108, 166);
    path(rear, frame, 7);
    path(rear, steel, 1);
    line(43, 158, 48, 152, const Color(0xffff643e), 4);
    line(74, 173, 108, 169, steel, 9);
    line(74, 174, 108, 170, frame, 6);
    line(74, 173, 76, 173, edge, 3);
    final stem = Path()
      ..moveTo(212, 171)
      ..lineTo(234, 168)
      ..lineTo(264, 121)
      ..lineTo(237, 30);
    path(stem, rubber, 16);
    path(stem, steel, 12);
    path(stem, frame, 9);
    line(235, 36, 257, 111, edge, 1);
    path(
      Path()
        ..moveTo(226, 34)
        ..cubicTo(216, 69, 269, 85, 251, 134),
      steel,
      1.35,
    );
    line(262, 121, 286, 173, frame, 12);
    line(263, 121, 285, 171, steel, 2);
    path(
      Path()
        ..moveTo(261, 153)
        ..quadraticBezierTo(280, 131, 306, 148),
      frame,
      5,
    );
    line(280, 158, 286, 173, edge, 7);
    line(281, 161, 286, 173, frame, 5);
    line(264, 124, 269, 135, accent, 4);
    line(258, 116, 265, 116, edge, 7);
    line(257, 117, 266, 117, rubber, 3);
    line(260, 123, 250, 131, frame, 5);
    line(209, 29, 246, 26, steel, 6);
    line(205, 29, 223, 28, frame, 8);
    line(231, 26, 238, 26, frame, 13);
    line(246, 25, 247, 28, accent, 5);
    line(217, 33, 224, 40, edge, 2);
    c.drawRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTWH(100, 162, 135, 17),
        const Radius.circular(7),
      ),
      Paint()..color = frame,
    );
    line(105, 163, 227, 163, edge, 2);
    line(110, 171, 224, 171, rubber, 7);
    line(119, 170, 191, 170, steel, 1);
    line(206, 170, 219, 170, accent, 2);
  }

  void _gauge(Canvas c, Offset center, Color accent) {
    final color = battery != null && battery! <= 15
        ? const Color(0xffff9866)
        : accent;
    if (battery != null && battery! > 0) {
      c.drawArc(
        Rect.fromCircle(center: center, radius: 116),
        math.pi * .9,
        math.pi * 1.2 * battery! / 100 * reveal,
        false,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 3.5
          ..strokeCap = StrokeCap.round
          ..color = color,
      );
    }
    void label(
      String text,
      double y,
      double size,
      Color tint, {
      bool bolt = false,
    }) {
      const icon = Icons.bolt_rounded;
      final tp = TextPainter(
        textDirection: TextDirection.ltr,
        maxLines: 1,
        text: TextSpan(
          style: TextStyle(
            fontFamily: 'Roboto',
            fontSize: size,
            fontWeight: FontWeight.w700,
            color: tint.withValues(alpha: reveal),
            letterSpacing: -.4,
          ),
          children: [
            if (bolt)
              TextSpan(
                text: String.fromCharCode(icon.codePoint),
                style: TextStyle(
                  fontFamily: icon.fontFamily,
                  package: icon.fontPackage,
                ),
              ),
            TextSpan(text: text),
          ],
        ),
      )..layout();
      final factor = math.min(1.0, 108 / tp.width);
      c.save();
      c.translate(center.dx, y + (1 - reveal) * 7);
      c.scale(factor);
      tp.paint(c, Offset(-tp.width / 2, -tp.height / 2));
      c.restore();
      tp.dispose();
    }

    label(
      battery == null ? '—' : '$battery%',
      center.dy - (total == null ? 35 : 44),
      17,
      color,
      bolt: charging,
    );
    label(
      range == null ? '—' : '${range!.toStringAsFixed(1)} km',
      center.dy - (total == null ? 0 : 14),
      29,
      paper,
    );
    if (total != null) _odometer(c, center + const Offset(0, 16), total!);
  }

  // Keep one whole-distance drum even below 1 km. The light wheel is tenths.
  void _odometer(Canvas canvas, Offset at, double km) {
    final digits = odometerDigits(km);
    final width = digits.length * 14.0;
    canvas.save();
    canvas.translate(at.dx, at.dy);
    canvas.scale(math.min(1.0, 106 / width));
    final rect = Rect.fromCenter(
      center: Offset.zero,
      width: width + 5,
      height: 23,
    );
    final casing = RRect.fromRectAndRadius(rect, const Radius.circular(4));
    canvas.saveLayer(
      rect.inflate(2),
      Paint()..color = Colors.white.withValues(alpha: reveal),
    );
    canvas.drawRRect(casing, Paint()..color = const Color(0xff070908));
    canvas.drawRRect(
      casing,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = .9
        ..color = const Color(0xff66706c),
    );
    const dark = LinearGradient(
      begin: Alignment.topCenter,
      end: Alignment.bottomCenter,
      colors: [
        Color(0xff0d100f),
        Color(0xff3c4240),
        Color(0xff242927),
        Color(0xff090b0b),
      ],
      stops: [0, .32, .6, 1],
    );
    const light = LinearGradient(
      begin: Alignment.topCenter,
      end: Alignment.bottomCenter,
      colors: [
        Color(0xff8b9089),
        Color(0xfff9f6e8),
        Color(0xffe9e6db),
        Color(0xff85877f),
      ],
      stops: [0, .32, .6, 1],
    );
    for (var i = 0; i < digits.length; i++) {
      final tenths = i == digits.length - 1;
      final wheel = Rect.fromLTWH(-width / 2 + i * 14 + .6, -9.5, 12.8, 19);
      canvas.drawRRect(
        RRect.fromRectAndRadius(wheel, const Radius.circular(1.4)),
        Paint()..shader = (tenths ? light : dark).createShader(wheel),
      );
      canvas.save();
      canvas.clipRect(wheel);
      final end = int.parse(digits[i]);
      final travel = (1 - reveal) * (1 + i * .48);
      final steps = travel.floor();
      for (var row = 0; row <= 1; row++) {
        final text = TextPainter(
          textDirection: TextDirection.ltr,
          text: TextSpan(
            text: '${(end - steps - row) % 10}',
            style: TextStyle(
              fontFamily: 'Roboto',
              fontSize: 15,
              fontWeight: FontWeight.w800,
              color: tenths ? const Color(0xff242420) : const Color(0xfffaf8ed),
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        )..layout();
        text.paint(
          canvas,
          Offset(
            wheel.center.dx - text.width / 2,
            -text.height / 2 + (travel - steps - row) * wheel.height,
          ),
        );
        text.dispose();
      }
      canvas.restore();
    }
    canvas.restore();
    canvas.restore();
  }

  @override
  bool shouldRepaint(ScooterArt oldDelegate) =>
      oldDelegate.active != active ||
      oldDelegate.battery != battery ||
      oldDelegate.range != range ||
      oldDelegate.total != total ||
      oldDelegate.reveal != reveal ||
      oldDelegate.charging != charging;
}
