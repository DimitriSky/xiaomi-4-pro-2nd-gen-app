import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../controls/skin.dart';
import '../controls/slab.dart';
import '../glass_motion.dart';
import 'display.dart';

class PocketRule extends CustomPainter {
  const PocketRule();
  @override
  void paint(Canvas c, Size size) {
    for (double x = 0; x < size.width; x += 5.6) {
      block(c, Rect.fromLTWH(x, 0, 2.2, 2.2));
    }
  }

  @override
  bool shouldRepaint(PocketRule old) => false;
}

class PocketMark extends CustomPainter {
  const PocketMark(this.front, this.progress);
  final bool front;
  final double progress;
  @override
  void paint(Canvas c, Size size) {
    c.save();
    c.scale(size.width / 16, size.height / 16);
    c.clipRect(Rect.fromLTWH(0, 0, (16 * progress).ceilToDouble(), 16));
    bitmap(c, const Rect.fromLTWH(0, 0, 16, 16), 16, const [
      0x03e0,
      0x03e0,
      0x0060,
      0x0060,
      0x0030,
      0x0030,
      0x0030,
      0x0018,
      0x0018,
      0x0018,
      0x0018,
      0x1ff8,
      0x1ff8,
      0,
      0,
      0,
    ]);
    void wheel(double x, bool large) {
      final r = large ? 3.5 : 2.5;
      final area = Rect.fromCircle(center: Offset(x, 16 - r), radius: r);
      stamp(c, capsule(area, r, 1), ink);
      stamp(c, capsule(area.deflate(large ? 2 : 1.5), 1.5, 1), lcd);
    }

    wheel(3.5, !front);
    wheel(12.5, front);
    c.restore();
  }

  @override
  bool shouldRepaint(PocketMark old) =>
      front != old.front || progress != old.progress;
}

class PocketIcon extends CustomPainter {
  const PocketIcon(this.reconnect);
  final bool reconnect;
  @override
  void paint(Canvas c, Size size) {
    // dart format off
    if (reconnect) {
      bitmap(c, Offset.zero & size, 16, const [
        0x07e0,0x1ff8,0x3818,0x700f,0x6007,0xe00f,0xc01f,0xc03f,
        0xc000,0xc000,0xe000,0x600c,0x701c,0x3838,0x1ff0,0x07c0,
      ]);
    } else {
      bitmap(c, Offset.zero & size, 16, const [
        0x00e0,0x00e0,0xffff,0xffff,0x00e0,
        0x0000,0x1c00,0xffff,0xffff,0x1c00,0x0000,
        0x00e0,0xffff,0xffff,0x00e0,0x00e0,
      ]);
    }
    // dart format on
  }

  @override
  bool shouldRepaint(PocketIcon old) => reconnect != old.reconnect;
}

class PocketSlab extends CustomPainter {
  const PocketSlab(this.slab, this.pose);
  final Slab slab;
  final GlassPose pose;
  @override
  void paint(Canvas c, Size size) {
    final face = pose.press > .3 ? const Color(0xffa8c7a0) : lcd;
    if (slab.raised && size.width == size.height) {
      final r = (Offset.zero & size).deflate(1);
      final dot = r.width / 18;
      stamp(c, stepped(r, dot, const [6, 4, 3, 2, 1, 1]), ink, depth: .8);
      stamp(c, stepped(r.deflate(dot), dot, const [5, 3, 2, 1, 1]), face);
      return;
    }
    final r = Offset.zero & size;
    final line = slab.selected ? 3.5 : 1.8;
    final radius = math.min(slab.radius, 12.0);
    stamp(c, capsule(r, radius, 2.4), ink, depth: 1);
    stamp(c, capsule(r.deflate(line), radius - line, 2.4), face);
    if (slab.selected) {
      block(c, Rect.fromLTWH(20, size.height - 7, size.width - 40, 3));
    }
  }

  @override
  bool shouldRepaint(PocketSlab old) =>
      slab != old.slab || pose.press != old.pose.press;
}

class PocketRocker extends CustomPainter {
  const PocketRocker(this.pose);
  final GlassPose pose;
  @override
  void paint(Canvas c, Size size) {
    final p = pose.position.clamp(0.0, 1.0);
    final track = Offset.zero & size;
    final on = p > .5;
    stamp(c, capsule(track, 8, 2), ink, depth: 2);
    if (!on) stamp(c, capsule(track.deflate(2), 6, 2), lcd);
    final side = size.height - 10;
    final thumb = Rect.fromLTWH(
      5.0 + ((size.width - size.height) * p).round(),
      5,
      side,
      side,
    );
    stamp(c, capsule(thumb, 5, 2), on ? lcd : ink);
  }

  @override
  bool shouldRepaint(PocketRocker old) => pose.position != old.pose.position;
}

void _print(Canvas c, ui.Image label, Size size, Color color) {
  c.drawImageRect(
    label,
    Rect.fromLTWH(0, 0, label.width.toDouble(), label.height.toDouble()),
    Offset.zero & size,
    Paint()
      ..filterQuality = FilterQuality.low
      ..colorFilter = ColorFilter.mode(color, BlendMode.srcIn),
  );
}

class PocketChoice extends CustomPainter {
  const PocketChoice(this.f);
  final ChoiceFrame f;
  @override
  void paint(Canvas c, Size size) {
    final r = Offset.zero & size;
    stamp(c, capsule(r, 12, 3), ink, depth: 2);
    stamp(c, capsule(r.deflate(2), 10, 2.5), lcd);
    _print(c, f.label, size, ink);
    if (f.pose.fill > 0) {
      final cell = Rect.fromLTWH(
        f.inset + f.cell * f.pose.position.clamp(0, f.count - 1),
        f.inset,
        f.cell * f.pose.fill,
        size.height - f.inset * 2,
      );
      final p = capsule(cell, 8, 2.5);
      stamp(c, p, ink);
      c.save();
      c.clipPath(p, doAntiAlias: false);
      _print(c, f.label, size, lcd);
      c.restore();
    }
  }

  @override
  bool shouldRepaint(PocketChoice old) => old.f != f;
}

class PocketLock extends CustomPainter {
  const PocketLock(this.open);
  final double open;
  @override
  void paint(Canvas c, Size size) => drawLock(
    c,
    Rect.fromCenter(
      center: size.center(Offset.zero),
      width: size.width,
      height: size.width * 1.25,
    ),
    ink,
    open,
  );
  @override
  bool shouldRepaint(PocketLock old) => open != old.open;
}

class PocketTrack extends CustomPainter {
  const PocketTrack(this.f, this.x);
  final LatchFrame f;
  final double x;

  // The rim scales with the bar height. The clearance to the inside edge
  // is fixed, including the stepped corners at both stops.
  static const _gap = 2.35;
  static double _rim(Size size) => size.height / 12;
  static Path _contour(Size size, Rect r) {
    // Use the round grip's 13-row quarter circle for both outlines.
    final radius = size.height / 2 - _rim(size) - _gap;
    return stepped(r, radius / 13, const [10, 7, 5, 4, 3, 2, 2, 1, 1]);
  }

  static Rect drawThumb(Canvas c, Size size, Rect bounds, {double press = 0}) {
    final inset = _rim(size) + _gap - (size.height - bounds.height) / 2;
    final thumb = bounds.deflate(inset + press * 1.5);
    stamp(c, _contour(size, thumb), lcd);
    return thumb;
  }

  static void channel(Canvas c, Size size) {
    final r = Offset.zero & size;
    final dot = _rim(size) / 2;
    stamp(c, stepped(r, dot, const [8, 6, 4.5, 3, 2, 1, 1, .5]), ink, depth: 1);
    stamp(
      c,
      stepped(r.deflate(dot), dot, const [7, 5, 3.5, 2, 1, .5, .5]),
      lcd,
    );
    stamp(c, _contour(size, r.deflate(_rim(size))), ink);
  }

  static void arrows(Canvas c, Offset start, {double alpha = 1}) {
    for (int i = 0; i < 3; i++) {
      bitmap(
        c,
        Rect.fromLTWH(start.dx + i * 13.6, start.dy - 9, 9, 16),
        6,
        const [48, 56, 28, 14, 7, 3, 7, 14, 28, 56, 48],
        lcd.withValues(alpha: alpha),
      );
    }
  }

  @override
  void paint(Canvas c, Size size) {
    channel(c, size);
    final spread = f.pose.fill;
    final opacity = (f.fade * (1 - spread) * (1 - 3 * f.slid)).clamp(0.0, 1.0);
    if (opacity > 0) {
      _print(c, f.label, size, lcd.withValues(alpha: opacity));
      if (!f.wide && f.target == true && f.phase < 0 && f.flash == 0) {
        arrows(c, Offset(f.handle.width + 17, size.height / 2), alpha: opacity);
      }
    }
    final bounds = Rect.fromCenter(
      center: Offset(x, size.height / 2 + 1.5 * f.press),
      width: ui.lerpDouble(f.handle.width, size.width - f.inset * 2, spread)!,
      height: f.handle.height,
    );
    final thumb = drawThumb(c, size, bounds, press: f.press);
    // Tick across the lower edge of the moving thumb while the motor replies.
    if (f.phase >= 0 || f.flash > 0) {
      for (int i = 0; i < 5; i++) {
        final filled = f.phase < 0 || ((i / 5 - f.phase) % 1) < .38;
        if (filled) {
          block(
            c,
            Rect.fromLTWH(x - 13 + i * 5.5, thumb.bottom - 10, 3.7, 3.7),
            ink.withValues(alpha: f.phase >= 0 ? 1 : f.flash),
          );
        }
      }
    }
  }

  @override
  bool shouldRepaint(PocketTrack old) => old.f != f || old.x != x;
}
