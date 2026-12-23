import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../controls/skin.dart';
import '../controls/slab.dart';
import '../glass_motion.dart';
import 'material.dart';

RRect _pill(Rect rect) =>
    RRect.fromRectAndRadius(rect, Radius.circular(rect.height / 2));

void _label(Canvas canvas, Size size, ui.Image label, Color color) {
  canvas.drawImageRect(
    label,
    Rect.fromLTWH(0, 0, label.width.toDouble(), label.height.toDouble()),
    Offset.zero & size,
    Paint()
      ..filterQuality = FilterQuality.low
      ..colorFilter = ColorFilter.mode(color, BlendMode.srcIn),
  );
}

class ClaySlot extends CustomPainter {
  const ClaySlot(this.parts, this.t, this.frame, this.center);
  final ClayParts parts;
  final double t, center;
  final LatchFrame frame;

  static void channel(Canvas c, ClayParts parts, Size size, double t) {
    final slot = _pill(Offset.zero & size);
    groove(c, slot, t);
    parts.texture(c, slot, .43);
  }

  @override
  void paint(Canvas c, Size size) {
    final f = frame;
    final spread = f.pose.fill;
    channel(c, parts, size, t);
    final opacity = f.fade * (1 - spread) * (1 - f.slid * 3).clamp(0, 1);
    if (opacity > 0) {
      _label(c, size, f.label, ink(t).withValues(alpha: opacity));
    }
    final rect = Rect.fromCenter(
      center: Offset(center, size.height / 2 + f.press * 1.5),
      width: ui.lerpDouble(f.handle.width, size.width - 2 * f.inset, spread)!,
      height: f.handle.height,
    ).deflate(f.press * 1.1);
    final knob = _pill(rect);
    button(
      c,
      parts,
      knob,
      t,
      depth: 1.35,
      press: f.press,
      tint: Color.lerp(const Color(0xfffff0df), pigment(t), f.flash * .23),
    );
    if (f.phase >= 0) {
      // A moving bead of pigment pressed into the rim while awaiting BLE.
      final path = Path()..addRRect(knob.deflate(4));
      final metric = path.computeMetrics().first;
      final end = metric.length * f.phase;
      final start = end - metric.length * .24;
      final trace = metric.extractPath(math.max(0, start), end);
      if (start < 0) {
        trace.addPath(
          metric.extractPath(metric.length + start, metric.length),
          Offset.zero,
        );
      }
      c.drawPath(
        trace,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 3
          ..strokeCap = StrokeCap.round
          ..color = pigment(t),
      );
    }
  }

  @override
  bool shouldRepaint(ClaySlot old) =>
      old.frame != frame || old.t != t || old.parts != parts;
}

class ClayLock extends CustomPainter {
  const ClayLock(this.open, this.t);
  final double open, t;
  @override
  void paint(Canvas c, Size size) {
    c.save();
    c.translate(size.width / 2, size.height / 2);
    c.scale(size.width / 26);
    final color = pigment(t);
    final dark = Color.lerp(color, Colors.black, .35)!;
    final glint = Color.lerp(color, Colors.white, .28)!;
    final shackle = Path()
      ..moveTo(-9 + 11 * open, -3)
      ..lineTo(-9 + 11 * open, -12 - 3 * open)
      ..relativeArcToPoint(
        const Offset(18, 0),
        radius: const Radius.circular(9),
      )
      ..relativeLineTo(0, 9 * (1 - open));
    final wire = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 5.8
      ..strokeCap = StrokeCap.round;
    final body = Path()
      ..fillType = PathFillType.evenOdd
      ..addRRect(RRect.fromRectXY(const Rect.fromLTWH(-16.5, -7, 33, 27), 6, 6))
      ..moveTo(-2, 6.8)
      ..arcToPoint(
        const Offset(2, 6.8),
        radius: const Radius.circular(4),
        largeArc: true,
      )
      ..lineTo(2, 11)
      ..arcToPoint(const Offset(-2, 11), radius: const Radius.circular(2))
      ..close();
    for (final shadow in [true, false]) {
      c.save();
      if (shadow) c.translate(0, 1.4);
      final shader = shadow
          ? null
          : LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [glint, color, dark],
              stops: const [0, .29, 1],
            ).createShader(shackle.getBounds().inflate(3));
      c.drawPath(
        shackle,
        wire
          ..color = dark
          ..shader = shader,
      );
      c.drawPath(
        body,
        Paint()
          ..color = dark
          ..shader = shadow
              ? null
              : LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [glint, color, dark],
                  stops: const [0, .17, 1],
                ).createShader(body.getBounds()),
      );
      c.restore();
    }
    c.restore();
  }

  @override
  bool shouldRepaint(ClayLock old) => old.t != t || old.open != open;
}

class ClaySlab extends CustomPainter {
  const ClaySlab(this.parts, this.t, this.slab, this.pose);
  final ClayParts parts;
  final double t;
  final Slab slab;
  final GlassPose pose;
  @override
  void paint(Canvas c, Size size) {
    final rect = RRect.fromRectXY(Offset.zero & size, slab.radius, slab.radius);
    button(
      c,
      parts,
      rect,
      t,
      depth: slab.raised ? 1 : .47,
      press: pose.press,
      tint: slab.tint == const Color(0xffff4a3a)
          ? const Color(0xffffddd1)
          : slab.raised
          ? null
          : mix(0xfff9efea, 0xfffff2ce, t),
    );
    if (slab.selected) {
      c.drawRRect(
        rect.deflate(1.2),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.5
          ..color = ink(t),
      );
    }
  }

  @override
  bool shouldRepaint(ClaySlab old) =>
      old.t != t || old.parts != parts || old.slab != slab || old.pose != pose;
}

class ClayRocker extends CustomPainter {
  const ClayRocker(this.parts, this.pose);
  final ClayParts parts;
  final GlassPose pose;
  @override
  void paint(Canvas c, Size size) {
    final t = pose.position.clamp(0.0, 1.0);
    groove(
      c,
      _pill(Offset.zero & size),
      0,
      depth: .66,
      tint: Color.lerp(base(0), pigment(0), t),
    );
    final point = Offset(
      size.height / 2 + (size.width - size.height) * t,
      size.height / 2,
    );
    button(
      c,
      parts,
      _pill(Rect.fromCircle(center: point, radius: size.height / 2 - 3)),
      0,
      depth: .45,
      press: pose.press,
    );
  }

  @override
  bool shouldRepaint(ClayRocker old) => old.pose != pose || old.parts != parts;
}

class ClayChoice extends CustomPainter {
  const ClayChoice(this.parts, this.frame);
  final ClayParts parts;
  final ChoiceFrame frame;
  @override
  void paint(Canvas c, Size size) {
    groove(c, _pill(Offset.zero & size), 0, depth: .8);
    final f = frame;
    if (f.pose.fill > .01) {
      final x = f.inset + (f.pose.position.clamp(0, f.count - 1) + .5) * f.cell;
      final rect = Rect.fromCenter(
        center: Offset(x, size.height / 2),
        width: f.cell * f.pose.fill,
        height: (size.height - f.inset * 2) * f.pose.fill,
      );
      button(c, parts, _pill(rect), 0, depth: .62, press: f.pose.press);
    }
    _label(c, size, f.label, ink(0));
  }

  @override
  bool shouldRepaint(ClayChoice old) =>
      old.frame != frame || old.parts != parts;
}

class ClayMark extends CustomPainter {
  const ClayMark(this.t, this.front, this.progress);
  final double t, progress;
  final bool front;
  @override
  void paint(Canvas c, Size size) {
    c.save();
    c.scale(size.width / 64);
    final path = Path()
      ..addOval(
        Rect.fromCircle(
          center: const Offset(11, 50),
          radius: front ? 6.5 : 7.5,
        ),
      )
      ..moveTo(18, 49)
      ..lineTo(31, 49)
      ..quadraticBezierTo(40, 49, 42, 41)
      ..lineTo(50, 5)
      ..moveTo(44, 4)
      ..lineTo(57, 5)
      ..addOval(
        Rect.fromCircle(
          center: const Offset(53, 50),
          radius: front ? 7.5 : 6.5,
        ),
      );
    final pen = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = 7
      ..color = ink(t);
    final metrics = path.computeMetrics().toList();
    var length = metrics.fold(0.0, (sum, m) => sum + m.length) * progress;
    for (final m in metrics) {
      if (length <= 0) break;
      c.drawPath(m.extractPath(0, length.clamp(0, m.length)), pen);
      length -= m.length;
    }
    c.restore();
  }

  @override
  bool shouldRepaint(ClayMark old) =>
      old.t != t || old.progress != progress || old.front != front;
}

class ClayArrows extends CustomPainter {
  const ClayArrows(this.color);
  final Color color;
  @override
  void paint(Canvas c, Size size) {
    c.save();
    c.translate(size.width / 2, size.height / 2);
    final pen = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 4.6
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..color = color;
    for (var i = 0; i < 2; i++) {
      c.drawPath(
        Path()
          ..moveTo(-11, -6)
          ..cubicTo(-6, -15, 6, -14, 11, -5)
          ..moveTo(11.5, -9)
          ..lineTo(11, -4)
          ..lineTo(6, -5),
        pen,
      );
      c.rotate(math.pi);
    }
    c.restore();
  }

  @override
  bool shouldRepaint(ClayArrows old) => old.color != color;
}
