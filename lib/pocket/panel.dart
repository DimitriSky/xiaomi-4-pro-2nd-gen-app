import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../art.dart' show odometerDigits;
import '../scooter.dart';
import 'display.dart';
import 'sprite.dart';

class PocketPanel extends StatelessWidget {
  const PocketPanel(this.d, {super.key, required this.landscape});
  final Dashboard d;
  final bool landscape;

  @override
  Widget build(BuildContext context) {
    final state = d.data?.locked;
    final status = state == null
        ? (d.busy ? 'Connecting' : 'Unknown')
        : state
        ? 'Locked'
        : 'Unlocked';
    final km = d.range;
    final total = d.data?.total;
    return LayoutBuilder(
      builder: (context, box) {
        // On a short landscape screen keep both rows of readings tall.
        // Only the illustration needs to shrink to fit alongside them.
        final width = landscape ? 1410.0 : 852.0;
        final height = landscape
            ? 510.0
            : (box.maxHeight * width / box.maxWidth).clamp(1230.0, 1480.0);
        final extra = height - 1160;
        final y = landscape ? 28.0 : 16 + extra * .52;
        final sprite = landscape
            ? const Rect.fromLTWH(867, 14, 504, 504 * PocketParts.heightRatio)
            : Rect.fromLTWH(
                28,
                y + 241 + extra * .05,
                795.6,
                795.6 * PocketParts.heightRatio,
              );
        final percent = d.data?.battery;
        // Neither the range nor the scooter moves when the motor responds.
        const tagWidth = 330.0;
        return FittedBox(
          child: SizedBox(
            width: width,
            height: height,
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                Positioned(
                  left: 43,
                  top: y,
                  width: 761 - tagWidth,
                  height: 200,
                  child: CustomPaint(painter: _Range(km)),
                ),
                Positioned(
                  left: 825 - tagWidth,
                  top: y + 26,
                  width: tagWidth,
                  height: 114,
                  child: Semantics(
                    liveRegion: true,
                    child: CustomPaint(
                      painter: _Tag(state),
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(114, 11, 25, 11),
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(
                            status,
                            maxLines: 1,
                            textScaler: TextScaler.noScaling,
                            style: pixels(64, lcd).copyWith(letterSpacing: .7),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                Positioned(
                  left: 44,
                  top: landscape ? 268 : y + 282,
                  width: 398,
                  height: 208,
                  child: TweenAnimationBuilder<double>(
                    tween: Tween(end: (percent ?? 0).toDouble()),
                    duration: Duration(
                      milliseconds: MediaQuery.disableAnimationsOf(context)
                          ? 0
                          : 360,
                    ),
                    builder: (_, level, _) => CustomPaint(
                      painter: _Battery(
                        percent,
                        level,
                        d.stats.charging == true,
                      ),
                    ),
                  ),
                ),
                Positioned.fromRect(
                  rect: sprite,
                  child: RepaintBoundary(
                    child: CustomPaint(
                      painter: PocketScooter(PocketParts.of(context)),
                    ),
                  ),
                ),
                Positioned(
                  left: landscape ? 468 : 80,
                  right: landscape ? 596 : 80,
                  top: landscape ? 315 : y + 1051 + extra * .12,
                  height: 106,
                  child: _Odometer(total),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _Tag extends CustomPainter {
  const _Tag(this.locked);
  final bool? locked;
  @override
  void paint(Canvas c, Size size) {
    final r = Offset.zero & size;
    stamp(c, stepped(r, 7.5, const [3, 2, 1]), ink, depth: 2);
    if (locked == null) {
      bitmap(c, const Rect.fromLTWH(39, 22, 49, 69), 5, const [
        14,
        17,
        1,
        2,
        4,
        0,
        4,
      ], lcd);
    } else {
      final left = locked! ? 33.0 : 22.0;
      drawLock(c, Rect.fromLTWH(left, 20, 56, 70), lcd, locked! ? 0 : 1);
    }
  }

  @override
  bool shouldRepaint(_Tag old) => locked != old.locked;
}

// Eleven-row digits for the battery and odometer. The distance has its own
// 24-row face, with a narrower 1 and the decimal on the same baseline.
// dart format off
const _numbers=[
  [62,127,99,99,99,99,99,99,99,127,62],
  [12,28,60,60,12,12,12,12,12,63,63],
  [62,127,99,7,14,28,56,112,96,127,127],
  [126,127,3,3,30,30,3,3,3,127,126],
  [6,14,30,54,102,102,127,127,6,6,6],
  [127,127,96,96,126,127,3,3,99,127,62],
  [62,127,99,96,126,127,99,99,99,127,62],
  [127,127,3,6,6,12,12,24,24,48,48],
  [62,127,99,99,62,62,99,99,99,127,62],
  [62,127,99,99,99,127,63,3,3,127,62],
];
const _top=[0x07f8,0x0ffc,0x1ffe];
const _bottom=[0x1ffe,0x0ffc,0x07f8];
const _sides=[0x3c0f,0x3c0f,0x3c0f,0x3c0f,0x3c0f,0x3c0f,0x3c0f];
const _middle=[0x1ffe,0x0ffc,0x0ffc,0x1ffe];
const _tall=[
  [..._top,..._sides,0x3c0f,0x3c0f,0x3c0f,0x3c0f,..._sides,..._bottom],
  [0x03c,0x07c,0x0fc,0x3fc,0x3fc,0x3fc,0x3fc,
    0x03c,0x03c,0x03c,0x03c,0x03c,0x03c,0x03c,0x03c,0x03c,0x03c,
    0x03c,0x03c,0x03c,0x03c,0x1ff,0x1ff,0x1ff],
  [..._top,0x3e1f,0x3c0f,0x3c0f,0x3c0f,0x000f,0x000f,0x001f,
    0x003e,0x007c,0x00f8,0x01f0,0x03e0,0x07c0,0x0f80,
    0x1f00,0x3e00,0x3c00,0x3c00,0x3fff,0x3fff,0x3fff],
  [..._top,0x3e1f,0x3c0f,0x3c0f,0x000f,0x000f,0x000f,0x001f,
    0x03fe,0x03fc,0x03fc,0x03fe,0x001f,0x000f,0x000f,
    0x000f,0x3c0f,0x3c0f,0x3e1f,..._bottom],
  [0x003c,0x007c,0x007c,0x00fc,0x00fc,0x01fc,0x03fc,0x03bc,0x073c,0x073c,
    0x0e3c,0x1c3c,0x1c3c,0x383c,0x383c,0x3fff,0x3fff,0x3fff,
    0x003c,0x003c,0x003c,0x003c,0x003c,0x003c],
  [0x3fff,0x3fff,0x3fff,0x3c00,0x3c00,0x3c00,0x3c00,0x3c00,0x3c00,
    0x3ff0,0x3ff8,0x3ffc,0x001e,0x000f,0x000f,0x000f,0x000f,
    0x000f,0x3c0f,0x3c0f,0x3e1f,..._bottom],
  [..._top,0x3e1f,0x3c0f,0x3c0f,0x3c00,0x3c00,0x3c00,0x3c00,
    0x3ff0,0x3ff8,0x3ffc,0x3e1e,..._sides,..._bottom],
  [0x3fff,0x3fff,0x3fff,0x000f,0x000f,0x001e,0x001e,0x003c,0x003c,0x0078,
    0x0078,0x00f0,0x00f0,0x01e0,0x01e0,0x03c0,0x03c0,0x0780,0x0780,
    0x0780,0x0780,0x0780,0x0780,0x0780],
  [..._top,..._sides,..._middle,..._sides,..._bottom],
  [..._top,0x3e1f,0x3c0f,0x3c0f,0x3c0f,0x3c0f,0x3c0f,0x3c0f,
    0x3fff,0x1fff,0x0fff,0x07ff,0x000f,0x000f,0x000f,
    0x3c0f,0x3c0f,0x3c1f,0x3e3f,..._bottom],
];
// dart format on
void _character(
  Canvas c,
  String n,
  Rect r, {
  Color color = ink,
  bool tall = false,
}) {
  if (n == '.') {
    block(
      c,
      Rect.fromLTWH(r.left, r.bottom - r.width * 1.16, r.width, r.width * 1.16),
      color,
    );
  } else if (n == '—') {
    block(
      c,
      Rect.fromCenter(center: r.center, width: r.width, height: r.height * .14),
      color,
    );
  } else if (tall) {
    bitmap(c, r, n == '1' ? 10 : 14, _tall[int.parse(n)], color);
  } else {
    bitmap(c, r, 7, _numbers[int.parse(n)], color);
  }
}

class _Range extends CustomPainter {
  const _Range(this.km);
  final double? km;
  @override
  void paint(Canvas c, Size size) {
    final text = km != null && km!.isFinite && km! >= 0 && km! < 1e10
        ? km!.toStringAsFixed(1)
        : '—';
    double width(String n) => switch (n) {
      '1' => 81,
      '.' => 32,
      _ => 114,
    };
    final cells = text.split('');
    final extent = cells.fold(0.0, (s, n) => s + width(n) + 10) + 81;
    c.save();
    final scale = math.min(1.0, size.width / extent);
    c.translate(0, size.height * (1 - scale) / 2);
    c.scale(scale);
    var x = 0.0;
    for (final cell in cells) {
      final rect = Rect.fromLTWH(x, 0, width(cell), 198);
      _character(
        c,
        cell,
        rect.shift(const Offset(1.5, 2.4)),
        color: echo,
        tall: true,
      );
      _character(c, cell, rect, tall: true);
      x += rect.width + 10;
    }
    final unit = TextPainter(
      text: TextSpan(text: 'km', style: pixels(61, const Color(0xff132e21))),
      textDirection: TextDirection.ltr,
    )..layout();
    unit.paint(c, Offset(x + 6, 137));
    unit.dispose();
    c.restore();
  }

  @override
  bool shouldRepaint(_Range old) => km != old.km;
}

class _Battery extends CustomPainter {
  const _Battery(this.percent, this.level, this.charging);
  final int? percent;
  final double level;
  final bool charging;
  @override
  void paint(Canvas c, Size size) {
    // A solid lightning mark means charging. At rest use the outline.
    const area = Rect.fromLTWH(4, 2, 67, 106);
    // dart format off
    const bolt = [
      0x006,0x00e,0x01c,0x03c,0x07c,0x0f8,0x1f8,0x3f8,0x7ff,0xffe,
      0xffc,0x1f8,0x1f0,0x3e0,0x3c0,0x380,0x300,0x600,0x400,
    ];
    const hollow = [
      0x006,0x00e,0x01c,0x034,0x064,0x0c8,0x188,0x308,0x60f,0xc06,
      0xf8c,0x118,0x130,0x260,0x2c0,0x380,0x300,0x600,0x400,
    ];
    // dart format on
    bitmap(c, area, 12, charging ? bolt : hollow);
    var x = 95.0;
    for (final n in (percent?.toString() ?? '—').split('')) {
      _character(c, n, Rect.fromLTWH(x, 12, 53, 85));
      x += 63;
    }
    // dart format off
    bitmap(c, Rect.fromLTWH(x + 3, 35, 50, 57), 12, const [
      0x70c,0xd8c,0xd98,0xd98,0xdb0,0x730,0x060,
      0x060,0x0ce,0x0db,0x19b,0x19b,0x31b,0x30e,
    ]);
    // dart format on
    const r = Rect.fromLTWH(0, 136, 382, 72);
    stamp(c, stepped(r, 5.5, const [2, 1]), ink, depth: 2);
    stamp(c, stepped(r.deflate(7), 5, const [1]), lcd);
    stamp(c, capsule(const Rect.fromLTWH(379, 150, 18, 44), 10, 5), ink);
    for (int i = 0; i < 10; i++) {
      final cell = Rect.fromLTWH(16 + 35.8 * i, 152, 29, 40);
      block(c, cell);
      final fill = (level / 10 - i).clamp(0.0, 1.0);
      if (fill < 1) {
        final inner = cell.deflate(4);
        block(
          c,
          Rect.fromLTRB(
            inner.left + inner.width * fill,
            inner.top,
            inner.right,
            inner.bottom,
          ),
          lcd,
        );
      }
    }
  }

  @override
  bool shouldRepaint(_Battery old) =>
      old.percent != percent || old.level != level || old.charging != charging;
}

class _Odometer extends StatelessWidget {
  const _Odometer(this.total);
  final double? total;
  @override
  Widget build(BuildContext context) {
    final digits = total == null ? '—' : odometerDigits(total!);
    return FittedBox(
      fit: BoxFit.scaleDown,
      child: Row(
        children: [
          for (final (index, n) in digits.split('').indexed)
            CustomPaint(
              size: const Size(83, 106),
              painter: _Drum(n, index == digits.length - 1),
            ),
        ],
      ),
    );
  }
}

class _Drum extends CustomPainter {
  const _Drum(this.n, this.last);
  final String n;
  final bool last;
  @override
  void paint(Canvas c, Size size) {
    // Recessed end caps frame the curved face of each drum. The tenths
    // drum reverses the colours but keeps its black end caps and sides.
    const rim = Rect.fromLTWH(1, 0, 81, 105);
    stamp(c, stepped(rim, 6.5, const [2, 1]), ink, depth: 2);
    for (final y in [7.0, 93.0]) {
      block(c, Rect.fromLTWH(16, y, 51, 3.5), lcd);
      final corner = y == 7 ? y + 3.5 : y - 4;
      block(c, Rect.fromLTWH(10, corner, 6, 4), lcd);
      block(c, Rect.fromLTWH(67, corner, 6, 4), lcd);
    }
    if (last) {
      stamp(c, capsule(const Rect.fromLTWH(9, 7, 63, 84), 10, 5), lcd);
    }
    final face = Rect.fromLTWH(n == '1' ? 19 : 24, 26, 36, 50);
    _character(c, n, face, color: last ? ink : lcd);
  }

  @override
  bool shouldRepaint(_Drum old) => old.n != n || old.last != last;
}
