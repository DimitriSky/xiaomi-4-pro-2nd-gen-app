import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../appearance.dart';
import '../controls/skin.dart';

class ClayParts extends ThemeAssets {
  ClayParts(super.images);

  static Future<ClayParts> load() async => ClayParts(
    await ThemeAssets.decode('clay', ['iris', 'poppy', 'figures', 'grain']),
  );

  static ClayParts of(BuildContext context) => context.assets! as ClayParts;

  void texture(Canvas canvas, RRect shape, [double amount = .32]) {
    canvas.drawRRect(
      shape,
      Paint()
        ..shader = ui.ImageShader(
          images['grain']!,
          TileMode.repeated,
          TileMode.repeated,
          Matrix4.diagonal3Values(.27, .27, 1).storage,
          filterQuality: FilterQuality.low,
        )
        ..color = Colors.white.withValues(alpha: amount)
        ..blendMode = BlendMode.overlay,
    );
  }
}

TextStyle rounded(double size, Color color, {double weight = 700}) => TextStyle(
  fontFamily: 'Fredoka',
  fontSize: size,
  height: 1,
  color: color,
  fontVariations: [FontVariation('wght', weight)],
);

/// The hue changes with the reported state. Nothing in this palette depends
/// on the position of the finger or the command currently in flight.
class ClayTone extends InheritedWidget {
  const ClayTone(this.warm, {required super.child, super.key});
  final double warm;

  static double of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<ClayTone>()?.warm ?? 0;
  @override
  bool updateShouldNotify(ClayTone oldWidget) => oldWidget.warm != warm;
}

Color mix(int a, int b, double t) => Color.lerp(Color(a), Color(b), t)!;
Color ink(double t) => mix(0xff2e2553, 0xff411e13, t);
Color pigment(double t) => mix(0xff473976, 0xffc93c2b, t);
Color base(double t) => mix(0xffdacdc8, 0xffffdc86, t);
Color shade(double t) => mix(0xff49311f, 0xff884915, t);

class ClayWall extends CustomPainter {
  const ClayWall(this.parts, this.warm, {this.footer = false});
  final double warm;
  final ClayParts parts;
  final bool footer;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final color = base(warm);
    final gradient = footer
        ? LinearGradient(
            end: Alignment.bottomCenter,
            stops: const [0, .15, 1],
            colors: [color.withAlpha(0), color, color],
            begin: const Alignment(0, -.83),
          )
        : RadialGradient(
            center: const Alignment(0, -.35),
            radius: .95,
            colors: [mix(0xffe5ddda, 0xffffe39c, warm), color],
          );
    canvas.drawRect(rect, Paint()..shader = gradient.createShader(rect));
    parts.texture(canvas, RRect.fromRectXY(rect, 0, 0), .43);
  }

  @override
  bool shouldRepaint(ClayWall old) =>
      old.warm != warm || old.parts != parts || old.footer != footer;
}

void shadow(Canvas c, RRect rr, Color color, double y, double blur) {
  c.drawRRect(
    rr.shift(Offset(0, y)),
    Paint()
      ..color = color
      ..maskFilter = MaskFilter.blur(BlurStyle.normal, blur),
  );
}

/// A rolled edge, warm reflected light at the base and two shadow scales:
/// a dark contact seam and the shadow from the large studio light.
void button(
  Canvas c,
  ClayParts parts,
  RRect rr,
  double t, {
  double depth = 1,
  double press = 0,
  Color? tint,
}) {
  final d = depth * (1 - .69 * press);
  final brown = shade(t);
  shadow(c, rr, brown.withValues(alpha: .35), 7 * d, 6 * d);
  shadow(c, rr, brown.withValues(alpha: .5), 2.5 * d, 1.6 * d);
  final top = tint ?? mix(0xfffff3e7, 0xfffff5db, t);
  c.drawRRect(
    rr,
    Paint()
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [
          Colors.white,
          top,
          Color.lerp(top, brown, .13)!,
          Color.lerp(top, brown, .38)!,
        ],
        stops: const [0, .075, .62, 1],
      ).createShader(rr.outerRect),
  );
  c.drawRRect(
    rr.deflate(.45 * depth),
    Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = .8 * depth
      ..color = const Color(0x56fffcf4),
  );
  parts.texture(c, rr, .53);
}

/// A hollow stamped into the surface. The top lip casts a shadow inwards.
void groove(Canvas c, RRect rr, double t, {double depth = 1, Color? tint}) {
  final color = tint ?? base(t);
  final d = depth;
  shadow(c, rr, const Color(0x96fff9ee), 2 * d, 1.8 * d);
  c.drawRRect(rr, Paint()..color = color);
  c.save();
  c.clipRRect(rr);
  final hole = Path()
    ..fillType = PathFillType.evenOdd
    ..addRect(rr.outerRect.inflate(36 * d))
    ..addRRect(rr.shift(Offset(1.5 * d, 6 * d)));
  c.drawPath(
    hole,
    Paint()
      ..color = shade(t).withValues(alpha: .46)
      ..maskFilter = MaskFilter.blur(BlurStyle.normal, 5 * d),
  );
  c.drawPath(
    hole,
    Paint()
      ..color = shade(t).withValues(alpha: .18)
      ..maskFilter = MaskFilter.blur(BlurStyle.normal, 1.9 * d),
  );
  c.restore();
}
