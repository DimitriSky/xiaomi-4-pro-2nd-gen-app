import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../glass2/look.dart';
import '../glass_motion.dart';

/// Black print on bare metal, and the one signal colour.
const steelInk = Color(0xff161615), signal = Color(0xfff0650f);

/// Parts of the Instrument theme, rendered by tool/instrument/bake.py.
/// Every picture carries a margin for the shadow it casts on the plate.
class Machined {
  Machined._(this._images);
  final Map<String, ui.Image> _images;
  static Machined? instance;
  static const scale = 3.0;

  /// Margin around the part, in dp.
  static const _parts = {
    'grain': 0.0,
    'scooter': 0.0,
    'knob': 22.0,
    'pill72': 22.0,
    'pill84': 22.0,
    'pill50': 14.0,
    'knob26': 10.0,
    'slot84': 10.0,
    'slot84on': 10.0,
    'slot96': 10.0,
    'slot96on': 10.0,
    'slot58': 10.0,
    'slot32': 6.0,
    'slot32on': 6.0,
    'button': 16.0,
    'action': 16.0,
    'range': 14.0,
    'battery': 14.0,
    'counter': 14.0,
    'lamp': 0.0,
    'lamplight': 0.0,
  };

  static Future<void> load() async {
    if (instance != null) return;
    Future<ui.Image> decode(String name) async {
      final data = await rootBundle.load('assets/instrument/$name.webp');
      final codec = await ui.instantiateImageCodec(data.buffer.asUint8List());
      final frame = await codec.getNextFrame();
      codec.dispose();
      return frame.image;
    }

    final images = await Future.wait(_parts.keys.map(decode));
    instance = Machined._(Map.fromIterables(_parts.keys, images));
  }

  static ui.Image? image(String name) => instance?._images[name];

  /// Draws a part so that its body, without the shadow, fills [body].
  static void draw(Canvas canvas, String name, Rect body, {Paint? paint}) {
    final picture = image(name);
    if (picture == null) return;
    final margin = _parts[name]!;
    final source =
        Offset.zero & Size(picture.width + 0.0, picture.height + 0.0);
    final k = body.height / (source.height / scale - 2 * margin);
    canvas.drawImageRect(
      picture,
      source,
      body.inflate(margin * k),
      paint ?? (Paint()..filterQuality = FilterQuality.medium),
    );
  }

  /// Draws a long part at any width. Its ends keep their shape.
  static void strip(Canvas canvas, String name, Rect body, {Paint? paint}) {
    final picture = image(name);
    if (picture == null) return;
    final p = paint ?? (Paint()..filterQuality = FilterQuality.medium);
    final margin = _parts[name]!;
    final width = picture.width + 0.0, height = picture.height + 0.0;
    final k = body.height / (height / scale - 2 * margin);
    final box = body.inflate(margin * k);
    final unit = scale / k; // picture pixels per dp on screen
    final end = math.min(margin * k + body.height / 2, box.width / 2);
    final cut = box.width - end;
    canvas.drawImageRect(
      picture,
      Rect.fromLTRB(0, 0, cut * unit, height),
      Rect.fromLTWH(box.left, box.top, cut, box.height),
      p,
    );
    canvas.drawImageRect(
      picture,
      Rect.fromLTRB(width - end * unit, 0, width, height),
      Rect.fromLTWH(box.left + cut, box.top, end, box.height),
      p,
    );
  }
}

/// The faceplate: bead-blasted aluminium in light from the upper left.
class SteelPlate extends CustomPainter {
  const SteelPlate({this.shade = true});

  /// Without shade only the grain is drawn, over whatever is below.
  final bool shade;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    if (shade) {
      canvas.drawRect(
        rect,
        Paint()
          ..shader = const LinearGradient(
            begin: Alignment(-.5, -1),
            end: Alignment(.4, 1),
            colors: [Color(0xffd4d1cc), Color(0xffcac7c1), Color(0xffbfbcb6)],
            stops: [0, .42, 1],
          ).createShader(rect),
      );
    }
    final grain = Machined.image('grain');
    if (grain == null) return;
    canvas.drawRect(
      rect,
      Paint()
        ..shader = ImageShader(
          grain,
          TileMode.repeated,
          TileMode.repeated,
          Matrix4.diagonal3Values(
            1 / Machined.scale,
            1 / Machined.scale,
            1,
          ).storage,
          filterQuality: FilterQuality.medium,
        ),
    );
  }

  @override
  bool shouldRepaint(SteelPlate old) => old.shade != shade;
}

/// A joint between two plates: a dark gap with light on its lower edge.
class Seam extends StatelessWidget {
  const Seam({super.key});
  @override
  Widget build(BuildContext context) => const Column(
    children: [
      SizedBox(
        width: double.infinity,
        height: 1.3,
        child: ColoredBox(color: Color(0xb3242320)),
      ),
      SizedBox(
        width: double.infinity,
        height: 1,
        child: ColoredBox(color: Color(0x73ffffff)),
      ),
    ],
  );
}

/// The Instrument version of a slab: a shallow milled pocket in the plate,
/// or a turned push button when it is [raised].
void paintSteelSlab(
  Canvas canvas,
  Size size, {
  required double radius,
  required bool raised,
  required GlassPose pose,
  bool alarm = false,
}) {
  final rect = Offset.zero & size;
  if (raised) {
    final pressed = Paint()
      ..filterQuality = FilterQuality.medium
      ..colorFilter = ColorFilter.mode(
        Colors.black.withValues(alpha: .10 * pose.press.clamp(0.0, 1.0)),
        BlendMode.srcATop,
      );
    (size.width - size.height).abs() < 1
        ? Machined.draw(canvas, 'button', rect, paint: pressed)
        : Machined.strip(canvas, 'action', rect, paint: pressed);
    return;
  }
  final shape = RRect.fromRectAndRadius(
    rect,
    Radius.circular(math.min(radius, 18)),
  );
  canvas.drawRRect(
    shape,
    Paint()
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: !alarm
            ? const [Color(0x2e000000), Color(0x0a000000), Color(0x2effffff)]
            : [
                signal.withValues(alpha: .30),
                signal.withValues(alpha: .17),
                signal.withValues(alpha: .13),
              ],
        stops: const [0, .10, 1],
      ).createShader(Rect.fromLTWH(0, 0, size.width, size.height)),
  );
  final line = Paint()..style = PaintingStyle.stroke;
  canvas.drawRRect(
    shape.deflate(.6),
    line
      ..strokeWidth = 1.2
      ..shader = const LinearGradient(
        begin: Alignment(-.3, -1),
        end: Alignment(.3, 1),
        colors: [Color(0x8c1f1d1a), Color(0x331f1d1a), Color(0x24ffffff)],
        stops: [0, .5, 1],
      ).createShader(rect),
  );
  canvas.drawRRect(
    shape.inflate(.5),
    line
      ..strokeWidth = 1
      ..shader = const LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [Color(0x00ffffff), Color(0xb3ffffff)],
        stops: [.4, 1],
      ).createShader(rect),
  );
}

/// The shutter is round where the knob carries it and leaves the same gap
/// around the knob as the slot does. [end] is the middle of the knob's cap.
RRect _shutter(double end, double height) => RRect.fromLTRBAndCorners(
  -20,
  0,
  end + height / 2,
  height,
  topRight: Radius.circular(height / 2),
  bottomRight: Radius.circular(height / 2),
);

/// The motor switch: a knob on an enamelled shutter in a milled slot. The
/// shutter is fixed to the knob, so sliding uncovers the signal colour.
class SteelLatch extends CustomPainter {
  const SteelLatch({
    required this.x,
    required this.width,
    required this.open,
    required this.label,
    required this.ink,
    required this.flash,
    required this.phase,
    required this.press,
  });

  /// Centre and width of the knob.
  final double x, width;

  /// How much of the signal colour may show, 0 when locked.
  final double open;
  final ui.Image? label;
  final double ink, flash, phase, press;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final name = size.height > 90 ? 'slot96' : 'slot84';
    Machined.strip(canvas, name, rect);
    if (open > 0) {
      canvas.save();
      canvas.clipRRect(
        _shutter(x + (width - size.height + 12) / 2, size.height),
      );
      Machined.strip(
        canvas,
        '${name}on',
        rect,
        paint: Paint()
          ..filterQuality = FilterQuality.medium
          ..color = Color.fromRGBO(0, 0, 0, open.clamp(0, 1)),
      );
      if (flash > 0) {
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            rect.deflate(4),
            Radius.circular(size.height / 2),
          ),
          Paint()
            ..blendMode = BlendMode.plus
            ..color = signal.withValues(alpha: .34 * flash),
        );
      }
      canvas.restore();
    }
    if (phase >= 0) {
      // A soft reflection runs along the slot while the scooter answers.
      final at = -.2 + 1.4 * phase;
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          rect.deflate(4),
          Radius.circular(size.height / 2),
        ),
        Paint()
          ..shader = LinearGradient(
            colors: const [
              Color(0x00ffffff),
              Color(0x5cffffff),
              Color(0x00ffffff),
            ],
            stops: [
              (at - .16).clamp(0.0, 1.0),
              at.clamp(0.0, 1.0),
              (at + .16).clamp(0.0, 1.0),
            ],
          ).createShader(rect),
      );
    }
    final print = label;
    if (print != null && ink > 0) {
      canvas.save();
      if (open > 0) {
        // The shutter covers the words in front of the knob.
        final cap = x + (width - size.height + 12) / 2;
        canvas.clipPath(
          Path.combine(
            PathOperation.difference,
            Path()..addRect(rect),
            Path.combine(
              PathOperation.intersect,
              Path()..addRRect(_shutter(cap, size.height)),
              Path()..addRect(
                Rect.fromLTRB(cap, 0, cap + size.height, size.height),
              ),
            ),
          ),
        );
      }
      canvas.drawImageRect(
        print,
        Offset.zero & Size(print.width + 0.0, print.height + 0.0),
        rect,
        Paint()
          ..filterQuality = FilterQuality.medium
          ..colorFilter = ColorFilter.mode(
            steelInk.withValues(alpha: .92 * ink.clamp(0.0, 1.0)),
            BlendMode.srcIn,
          ),
      );
      canvas.restore();
    }
    final body = Rect.fromCenter(
      center: Offset(x, size.height / 2),
      width: width,
      height: size.height - 12,
    );
    // A round knob is turned, a long one is brushed along its length.
    final long = ((width - body.height) / 18).clamp(0.0, 1.0);
    final shade = ColorFilter.mode(
      Colors.black.withValues(alpha: .05 * press.clamp(0.0, 1.0)),
      BlendMode.srcATop,
    );
    if (long > 0) {
      Machined.strip(
        canvas,
        size.height > 90 ? 'pill84' : 'pill72',
        body,
        paint: Paint()
          ..filterQuality = FilterQuality.medium
          ..colorFilter = shade,
      );
    }
    if (long < 1) {
      Machined.draw(
        canvas,
        'knob',
        Rect.fromCenter(
          center: body.center,
          width: body.height,
          height: body.height,
        ),
        paint: Paint()
          ..filterQuality = FilterQuality.medium
          ..color = Color.fromRGBO(0, 0, 0, 1 - long)
          ..colorFilter = shade,
      );
    }
  }

  @override
  bool shouldRepaint(SteelLatch old) => true;
}

/// One of a few: a metal key that slides over printed options.
class SteelChoice extends CustomPainter {
  const SteelChoice({
    required this.x,
    required this.width,
    required this.shown,
    required this.label,
  });
  final double x, width, shown;
  final ui.Image? label;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    Machined.strip(canvas, 'slot58', rect);
    if (shown > .02) {
      Machined.strip(
        canvas,
        'pill50',
        Rect.fromCenter(
          center: Offset(x, size.height / 2),
          width: width,
          height: size.height - 10,
        ),
        paint: Paint()
          ..filterQuality = FilterQuality.medium
          ..color = Color.fromRGBO(0, 0, 0, shown.clamp(0, 1)),
      );
    }
    final print = label;
    if (print == null) return;
    canvas.drawImageRect(
      print,
      Offset.zero & Size(print.width + 0.0, print.height + 0.0),
      rect,
      Paint()
        ..filterQuality = FilterQuality.medium
        ..colorFilter = const ColorFilter.mode(steelInk, BlendMode.srcIn),
    );
  }

  @override
  bool shouldRepaint(SteelChoice old) =>
      old.x != x ||
      old.width != width ||
      old.shown != shown ||
      old.label != label;
}

/// A small slide switch. The signal colour shows when it is on.
class SteelRocker extends CustomPainter {
  const SteelRocker(this.pose);
  final GlassPose pose;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final on = pose.position.clamp(0.0, 1.0);
    final x = 16 + 22 * on;
    Machined.draw(canvas, 'slot32', rect);
    if (on > 0) {
      canvas.save();
      canvas.clipRRect(_shutter(x, size.height));
      Machined.draw(
        canvas,
        'slot32on',
        rect,
        paint: Paint()
          ..filterQuality = FilterQuality.medium
          ..color = Color.fromRGBO(0, 0, 0, (on * 6).clamp(0, 1)),
      );
      canvas.restore();
    }
    Machined.draw(
      canvas,
      'knob26',
      Rect.fromCenter(center: Offset(x, 16), width: 26, height: 26),
    );
  }

  @override
  bool shouldRepaint(SteelRocker old) => old.pose != pose;
}

/// The engraved scooter, 372 by 318 dp at full size.
class SteelScooter extends CustomPainter {
  const SteelScooter();
  static const size = Size(372, 318);

  @override
  void paint(Canvas canvas, Size size) =>
      Machined.draw(canvas, 'scooter', Offset.zero & size);

  @override
  bool shouldRepaint(SteelScooter old) => false;
}

/// Print on metal: ink with a hairline of light under it.
TextStyle printed(
  double size, {
  double weight = 500,
  double width = 100,
  double spacing = 0,
  double? height,
  Color color = steelInk,
}) =>
    mona(
      size,
      weight: weight,
      width: width,
      spacing: spacing,
      height: height,
      color: color,
    ).copyWith(
      shadows: const [Shadow(color: Color(0x80ffffff), offset: Offset(0, .8))],
    );
