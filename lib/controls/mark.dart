import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../appearance.dart';
import '../brand.dart';
import 'look.dart';

/// The Glass v2 mark: a scooter and a key in one line. The large wheel is the
/// bow of the key, the deck is its shaft and the handlebar is the bit.
/// [front] puts the large wheel at the front.
class KeyLine extends CustomPainter {
  const KeyLine({
    required this.day,
    this.progress = 1,
    this.front = false,
    this.glow = true,
    this.ink,
    this.dotColor,
  });
  final bool day, front, glow;

  /// Printed in one colour instead of glowing, except for the dot.
  final Color? ink, dotColor;
  final double progress;

  static Path line(bool front) => front
      ? (Path()
          ..moveTo(26, 78)
          ..lineTo(60, 78)
          ..addArc(
            Rect.fromCircle(center: const Offset(77, 71), radius: 16),
            2.72,
            math.pi * 1.99999,
          )
          ..moveTo(70, 56.6)
          ..lineTo(58, 15)
          ..lineTo(41, 15))
      : (Path()
          ..addArc(
            Rect.fromCircle(center: const Offset(23, 71), radius: 16),
            0,
            -math.pi * 1.99999,
          )
          ..moveTo(39, 71)
          ..lineTo(57, 71)
          ..cubicTo(69, 71, 74, 66, 72, 54)
          ..lineTo(65.5, 15)
          ..lineTo(49, 15));

  static Offset dot(bool front) =>
      front ? const Offset(11, 78) : const Offset(84, 78);

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.width / 100, size.height / 100);
    final drawn = Path();
    final metrics = line(front).computeMetrics().toList();
    var left = metrics.fold(0.0, (n, m) => n + m.length) * progress;
    for (final m in metrics) {
      if (left <= 0) break;
      drawn.addPath(m.extractPath(0, left.clamp(0, m.length)), Offset.zero);
      left -= m.length;
    }
    final light = LinearGradient(
      begin: Alignment.bottomLeft,
      end: Alignment.topRight,
      colors: day
          ? const [Color(0xffd92a10), Color(0xfff06a1a), Color(0xffffa53a)]
          : const [Color(0xffff3a1c), Color(0xffff8a3c), Color(0xfffff0d8)],
      stops: const [.08, .48, .88],
    ).createShader(const Rect.fromLTWH(0, 0, 100, 100));
    final stroke = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    if (!day && glow && ink == null) {
      canvas.drawPath(
        drawn,
        stroke
          ..strokeWidth = 12
          ..color = const Color(0x59ff6a2a)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 9),
      );
    }
    canvas.drawPath(
      drawn,
      stroke
        ..strokeWidth = 8.5
        ..color = ink ?? Colors.white
        ..maskFilter = null
        ..shader = ink == null ? light : null,
    );
    if (progress > .55) {
      canvas.drawCircle(
        dot(front),
        9 * Curves.easeOutBack.transform(((progress - .55) / .45).clamp(0, 1)),
        Paint()
          ..color = dotColor != null
              ? dotColor!
              : front
              ? (day ? const Color(0xffdd3412) : const Color(0xffff4a24))
              : (day ? const Color(0xfff06a1a) : const Color(0xffffb072)),
      );
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(KeyLine old) =>
      old.day != day ||
      old.progress != progress ||
      old.front != front ||
      old.ink != ink ||
      old.dotColor != dotColor;
}

/// Mark and wordmark. The mark draws itself while the letters arrive with one
/// of the original logo's five entrances, never the same one twice in a row.
class KeyBrand extends StatefulWidget {
  const KeyBrand({
    super.key,
    required this.replay,
    this.front = false,
    this.motion = true,
  });
  final int replay;
  final bool front, motion;
  @override
  State<KeyBrand> createState() => _KeyBrandState();
}

class _KeyBrandState extends State<KeyBrand>
    with SingleTickerProviderStateMixin {
  final _entrances = LogoBag();
  late LogoMotion _entrance = _entrances.next();
  late final _draw = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1500),
    value: 1,
  );

  @override
  void initState() {
    super.initState();
    if (widget.motion) _draw.forward(from: 0);
  }

  @override
  void didUpdateWidget(KeyBrand oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!widget.motion) {
      _draw.value = 1;
    } else if (oldWidget.replay != widget.replay ||
        oldWidget.front != widget.front ||
        !oldWidget.motion) {
      _entrance = _entrances.next();
      _draw.forward(from: 0);
    }
  }

  @override
  void dispose() {
    _draw.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final f = context.finish;
    final style =
        f.skin!.brandStyle(context) ??
        mona(17, weight: 600, width: 112, color: f.text);
    final word = Text('ScooterKey', style: style);
    return FittedBox(
      fit: BoxFit.scaleDown,
      alignment: Alignment.centerLeft,
      child: AnimatedBuilder(
        animation: _draw,
        builder: (context, _) {
          final t = MediaQuery.disableAnimationsOf(context) ? 1.0 : _draw.value;
          return Row(
            children: [
              CustomPaint(
                size: Size.square(f.skin!.markSize),
                painter: f.skin!.logo(
                  context,
                  widget.front,
                  Curves.easeInOutCubic.transform((t / .72).clamp(0, 1)),
                ),
              ),
              const SizedBox(width: 10),
              LogoLetters(
                'ScooterKey',
                progress: t,
                motion: _entrance,
                style: style,
                accent: f.accent,
                child: word,
              ),
            ],
          );
        },
      ),
    );
  }
}

/// The launcher icon: the mark as a lit filament above a dark, polished floor.
/// [scale] is the size of the mark. Adaptive layers are drawn separately.
void paintAppIcon(
  Canvas canvas,
  double size, {
  bool ground = true,
  bool mark = true,
  double scale = .62,
  bool front = false,
}) {
  final rect = Offset.zero & Size.square(size);
  if (ground) {
    canvas.drawRect(
      rect,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xff15242a), Color(0xff0b1417), Color(0xff06090b)],
          stops: [0, .55, 1],
        ).createShader(rect),
    );
    // Light pooled on the floor under the wheels.
    canvas.save();
    canvas.translate(size * .5, size * (.5 + scale * .40));
    canvas.scale(1, .34);
    canvas.drawCircle(
      Offset.zero,
      size * scale * .92,
      Paint()
        ..shader =
            const RadialGradient(
              colors: [
                Color(0x9cff5a1e),
                Color(0x5cff5220),
                Color(0x1fff4a1a),
                Color(0x00ff4a1a),
              ],
              stops: [0, .3, .66, 1],
            ).createShader(
              Rect.fromCircle(center: Offset.zero, radius: size * scale * .92),
            ),
    );
    canvas.restore();
  }
  if (!mark) return;
  final side = size * scale;
  canvas.save();
  // The drawing is slightly heavier at the bottom. Shift the front-wheel
  // variant slightly right so the lower rear dot and front wheel have equal
  // clearance inside both circular and rounded-square launcher masks.
  final dx = front ? side * .018 : side * .005;
  final dy = side * .005;
  canvas.translate((size - side) / 2 + dx, (size - side) / 2 + dy);
  KeyLine(day: false, front: front).paint(canvas, Size.square(side));
  // A thin highlight turns the stroke into a glass tube.
  canvas.scale(side / 100);
  canvas.translate(-.9, -1.1);
  canvas.drawPath(
    KeyLine.line(front),
    Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.7
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..color = const Color(0x73fff4e4),
  );
  canvas.drawArc(
    Rect.fromCircle(
      center: KeyLine.dot(front) + const Offset(.9, 1.1),
      radius: 5.6,
    ),
    math.pi * 1.02,
    math.pi * .62,
    false,
    Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.7
      ..strokeCap = StrokeCap.round
      ..color = const Color(0xa6fff8ee),
  );
  canvas.restore();
}
