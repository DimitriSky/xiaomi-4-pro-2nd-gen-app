import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import 'appearance.dart';
import 'glass2/look.dart';
import 'instrument/parts.dart';
import 'glass_motion.dart';

/// Ribbed glass from the Magnetic Theme and Confirm controls.
const glassHeight = 96.0;
const lockBlue = Color(0xff62adff);
const unlockGreen = Color(0xff32e4a4);
const glassInk = Color(0xfff8f5f1);

ui.FragmentProgram? _refraction;
Future<void> loadGlass() async {
  await (Glass2.load(), Machined.load()).wait;
  _refraction ??= await ui.FragmentProgram.fromAsset('shaders/magnetic.frag');
}

/// The two engraved lock symbols stay fixed to the track. The lens samples
/// this texture through its curved surface as it slides over the symbols.
class GlassPlate {
  final shader = _refraction?.fragmentShader();
  ui.Image? _image;
  Size? _size;

  void layout(Size size) {
    if (_size == size || shader == null) return;
    _size = size;
    _image?.dispose();
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder)..scale(3);
    for (final open in [false, true]) {
      final icon = open ? Icons.lock_open_rounded : Icons.lock_rounded;
      final mark = TextPainter(
        textDirection: TextDirection.ltr,
        text: TextSpan(
          text: String.fromCharCode(icon.codePoint),
          style: TextStyle(
            fontFamily: icon.fontFamily,
            package: icon.fontPackage,
            fontSize: 29,
            color: Colors.white,
          ),
        ),
      )..layout();
      final x = size.width / 4 + 4;
      mark.paint(
        canvas,
        Offset(
          (open ? size.width - x : x) - mark.width / 2,
          (size.height - mark.height) / 2,
        ),
      );
      mark.dispose();
    }
    final picture = recorder.endRecording();
    _image = picture.toImageSync(
      (size.width * 3).ceil(),
      (size.height * 3).ceil(),
    );
    picture.dispose();
    shader!.setImageSampler(0, _image!);
  }

  void refract(Canvas c, Size size, double center, bool day) {
    final lens = shader!;
    lens
      ..setFloat(0, size.width)
      ..setFloat(1, size.height)
      ..setFloat(2, _size!.width)
      ..setFloat(3, _size!.height)
      ..setFloat(4, center)
      ..setFloat(5, day ? 1 : 0);
    c.drawRect(Offset.zero & size, Paint()..shader = lens);
  }

  void dispose() {
    shader?.dispose();
    _image?.dispose();
  }
}

class GlassBed extends CustomPainter {
  const GlassBed({this.day = false, this.ribbed = false, required this.pose});
  final GlassPose pose;
  final bool ribbed, day;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final pill = RRect.fromRectAndRadius(
      rect,
      Radius.circular(size.height / 2),
    );
    final paint = Paint();
    canvas.drawRRect(
      pill,
      paint
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: day
              ? const [Color(0xffc9c0b1), Color(0xffd4ccbf), Color(0xffe0d8cd)]
              : const [Color(0xff040406), Color(0xff0b0b0e), Color(0xff111114)],
          stops: const [0, .43, 1],
        ).createShader(rect),
    );
    canvas.save();
    canvas.clipRRect(pill);
    paint
      ..shader = null
      ..style = PaintingStyle.stroke
      ..strokeWidth = 5
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4)
      ..color = day ? const Color(0x52645033) : const Color(0xbe000000);
    canvas.drawRRect(pill.shift(const Offset(0, 2)), paint);
    if (ribbed) {
      paint
        ..maskFilter = null
        ..color = day ? const Color(0x3028231c) : const Color(0x1dffffff)
        ..strokeWidth = .9;
      for (
        var x = size.width / 2;
        x < size.width;
        x += size.height * 19 / 234
      ) {
        canvas.drawLine(Offset(x, 0), Offset(x, size.height), paint);
        if (x != size.width / 2) {
          final left = size.width - x;
          canvas.drawLine(Offset(left, 0), Offset(left, size.height), paint);
        }
      }
    }
    canvas.restore();
    canvas.drawRRect(
      pill,
      paint
        ..maskFilter = null
        ..strokeWidth = .8
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: day
              ? const [Color(0x50645033), Colors.white]
              : const [Colors.black, Color(0x1cffffff)],
        ).createShader(rect)
        ..color = Colors.white,
    );
    if (pose.power > 0) {
      canvas.drawRRect(
        pill,
        paint
          ..strokeWidth = 1.1
          ..shader = _spot(pose.lamp, size.height, pose.power * .65),
      );
    }
  }

  @override
  bool shouldRepaint(GlassBed old) =>
      old.day != day || old.ribbed != ribbed || old.pose != pose;
}

Shader _spot(Offset point, double radius, double alpha) => ui.Gradient.radial(
  point,
  radius,
  [
    for (final factor in [1.0, .78, .21, 0.0])
      Colors.white.withValues(alpha: alpha * factor),
  ],
  [0, .29, .68, 1],
);

// Project the light onto either the straight edge or the rounded cap. The
// broad reflection follows more slowly, with a second return across the rim.
void _reflect(Canvas c, Size size, RRect pill, Offset pointer, double power) {
  if (power <= 0) return;
  final center = size.center(Offset.zero);
  final a = center.dx, b = center.dy;
  final d = pointer - center;
  final ray = d - Offset(0, b * .13);
  final u = ray / math.max(.001, ray.distance);
  final flat = a - b;
  var length = b / math.max(.00001, u.dy.abs());
  if ((length * u.dx).abs() > flat) {
    length =
        flat * u.dx.abs() +
        math.sqrt(math.max(0, b * b - flat * flat * u.dy * u.dy));
  }
  final p = u * length;
  final hot = power * math.min(1.0, ray.distance / (b * .54));
  final soft = Offset(
    a * d.dx / Offset(d.dx, a * 1.1).distance,
    b * d.dy / Offset(d.dy, b * 1.7).distance,
  );
  final paint = Paint();
  c.save();
  c.clipRRect(pill);
  c.drawRRect(
    pill,
    paint..shader = _spot(center + soft, b * 1.44, power * .16),
  );
  c.drawRRect(pill, paint..shader = _spot(center + p, b * .72, hot * .22));
  void rim(Offset at, double r, double strength, double width) {
    c.drawRRect(
      pill.deflate(width / 2),
      paint
        ..style = PaintingStyle.stroke
        ..strokeWidth = width
        ..shader = _spot(center + at, b * r, strength),
    );
  }

  rim(p, 1.35, hot * .21, 3.5);
  rim(p, 1.28, hot, 1.2);
  rim(-p, .97, hot * .58, 1);
  rim(p, .44, hot, .85);
  c.restore();
}

Path _wave(Size size, double fill, double phase, {bool back = false}) {
  final w = size.width, h = size.height;
  final amp = math.min(1.0, math.min(fill, 1 - fill) * 14) * h * .071;
  final wave = Path()..moveTo(-2, 0);
  for (int i = 0; i <= 44; i++) {
    final d = i / 44;
    final t = back ? -phase : phase;
    final offset =
        amp * (.65 * math.sin(t + d * 5.7) + .36 * math.cos(d * 8 - t * .57));
    wave.lineTo(w * fill + (back ? h * .047 + offset * .84 : offset), h * d);
  }
  return wave
    ..lineTo(-2, h)
    ..close();
}

enum ConfirmationTone {
  locked(unlockGreen, Color(0xff072b20), [
    Color(0xff7bd9b7),
    Color(0xff0ab07b),
    Color(0xff05a572),
    Color(0xff2bac80),
    Color(0xff158766),
  ]),
  unlocked(lockBlue, Color(0xff061f39), [
    Color(0xffb0dcff),
    Color(0xff68baff),
    Color(0xff499ff7),
    Color(0xff67aff6),
    Color(0xff357dc6),
  ]);

  const ConfirmationTone(this.glow, this.ink, this.colors);
  final Color glow, ink;
  final List<Color> colors;
}

class GlassLens extends CustomPainter {
  const GlassLens({
    required this.pose,
    this.day = false,
    this.fluted = true,
    this.scanning = false,
    this.plate,
    this.origin = Offset.zero,
    this.tone = ConfirmationTone.locked,
    this.confirmation,
  });
  final ConfirmationTone tone;
  final double? confirmation;
  final bool day, fluted, scanning;
  final GlassPlate? plate;
  final Offset origin;
  final GlassPose pose;
  bool get slider => plate != null;
  double get fill => pose.fill;

  @override
  void paint(Canvas c, Size size) {
    final w = size.width, h = size.height;
    final rect = Offset.zero & size;
    final pill = RRect.fromRectAndRadius(rect, Radius.circular(h / 2));
    final p = Paint()
      ..color = day ? const Color(0x4860513a) : const Color(0xbf000000)
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 5);
    c.drawRRect(pill.shift(const Offset(1, 4)), p);
    p
      ..maskFilter = null
      ..color = Colors.white
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: day
            ? const [
                Color(0xfff2efe9),
                Color(0xffe7e3db),
                Color(0xffdcd6cc),
                Color(0xffd7cfc3),
                Color(0xffe8e4dc),
                Color(0xffe5e0d6),
              ]
            : const [
                Color(0xff494545),
                Color(0xff302e2e),
                Color(0xff151518),
                Color(0xff0c0c0f),
                Color(0xff17171b),
                Color(0xff171719),
              ],
        stops: const [0, .075, .3, .51, .88, 1],
      ).createShader(rect);
    c.drawRRect(pill, p);
    c.save();
    c.clipRRect(pill);
    p.shader = const LinearGradient(
      begin: Alignment(-.66, -1.04),
      end: Alignment(-.56, -.32),
      colors: [Color(0x73ffffff), Color(0x1affffff), Color(0x00ffffff)],
      stops: [0, .22, 1],
    ).createShader(rect);
    c.drawRect(rect, p);
    p
      ..shader = null
      ..style = PaintingStyle.stroke;
    if (plate?.shader != null) {
      plate!.refract(c, size, origin.dx + w / 2, day);
    } else if (fluted) {
      for (var side = 0; side < 2; side++) {
        c.save();
        if (side == 1) {
          c.translate(w, 0);
          c.scale(-1, 1);
        }
        p
          ..color = day ? const Color(0x3028231c) : const Color(0x36ffffff)
          ..strokeWidth = 1.2;
        c.drawOval(
          Rect.fromCenter(
            center: Offset(h * .09, h / 2),
            width: h * .107,
            height: h * .31,
          ),
          p,
        );
        final pitch = slider ? w / 10 : h * .114;
        for (var i = 1; i <= (slider ? 4 : 6); i++) {
          final x = h * .09 + i * pitch;
          final bend = slider ? (5 - i) * h * .048 : h * .1;
          p
            ..color = (day ? const Color(0xff28231c) : glassInk).withValues(
              alpha: slider ? .14 : .23 * math.pow(1 - i / 7, 1.8),
            )
            ..strokeWidth = slider ? 1.1 : .9;
          c.drawPath(
            Path()
              ..moveTo(x + bend, -1)
              ..cubicTo(x, -1, x, h * .15, x, h / 2)
              ..cubicTo(x, h * .85, x, h + 1, x + bend, h + 1),
            p,
          );
        }
        c.restore();
      }
    }
    if (scanning) {
      // A travelling reflection marks an outstanding request without claiming a percentage.
      final x = ((pose.phase / (2 * math.pi)) % 1 * 1.9 - .45) * w;
      final tint = day ? const Color(0xff0c966e) : unlockGreen;
      c.drawRect(
        rect,
        Paint()
          ..shader = LinearGradient(
            begin: const Alignment(-1, -.25),
            end: const Alignment(1, .25),
            colors: [
              tint.withValues(alpha: 0),
              tint.withValues(alpha: .24),
              Colors.white.withValues(alpha: .48),
              tint.withValues(alpha: .13),
              tint.withValues(alpha: 0),
            ],
            stops: const [0, .4, .56, .65, 1],
          ).createShader(Rect.fromLTWH(x - w * .36, 0, w * .72, h)),
      );
    }
    if (confirmation != null) {
      // A stationary ripple and the halo share the next control's color.
      p
        ..style = PaintingStyle.fill
        ..color = Colors.white
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: tone.colors,
          stops: const [0, .36, .7, .91, 1],
        ).createShader(rect);
      c.drawRect(rect, p);
      c.drawRect(
        rect,
        p
          ..shader = const LinearGradient(
            colors: [Color(0x19000000), Color(0x00ffffff), Color(0x39ffffff)],
            stops: [0, .55, 1],
          ).createShader(rect),
      );
      final t = (confirmation! / .52).clamp(0.0, 1.0);
      if (t < 1) {
        final radius = w * (.10 + .60 * Curves.easeOutQuad.transform(t));
        c.drawRect(
          rect,
          p
            ..shader = ui.Gradient.radial(
              rect.center,
              radius,
              [
                Colors.transparent,
                Colors.transparent,
                Colors.white.withValues(alpha: .18 * (1 - t)),
                Colors.transparent,
                Colors.white.withValues(alpha: .46 * (1 - t)),
                Colors.transparent,
              ],
              [0, .50, .59, .69, .78, 1],
            ),
        );
      }
    } else if (fill > 0) {
      final x = fill * w;
      final wave = _wave(size, fill, pose.phase);
      c.drawPath(
        _wave(size, fill, pose.phase, back: true),
        Paint()..color = const Color(0x6bffe2b6),
      );
      p
        ..style = PaintingStyle.fill
        ..color = Colors.white
        ..shader = const LinearGradient(
          colors: [Color(0xfff68635), Color(0xffffbc80), Color(0xffffe2b7)],
        ).createShader(Rect.fromLTWH(x - w * .6, 0, w * .6, h));
      c.drawPath(wave, p);
      c.drawPath(
        wave,
        p
          ..shader = const LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              Color(0xb0ffefcf),
              Color(0x00fff2d0),
              Color(0x27d33f0d),
              Color(0x5afff0d9),
              Color(0x7dc58c53),
            ],
            stops: [0, .38, .69, .937, 1],
          ).createShader(rect),
      );
      c.drawPath(
        wave,
        p
          ..shader = null
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.2
          ..color = const Color(0xfffff6d8),
      );
    }
    c.restore();
    p
      ..style = PaintingStyle.stroke
      ..color = Colors.white
      ..strokeWidth = 1.25
      ..shader = const LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [
          Color(0x85ffffff),
          Color(0x1fffffff),
          Color(0x06ffffff),
          Color(0x32ffffff),
          Color(0x66fff8ed),
        ],
        stops: [0, .29, .57, .87, 1],
      ).createShader(rect);
    c.drawRRect(pill.deflate(.6), p);
    c.save();
    c.clipRect(Rect.fromLTWH(0, h / 2, w, h / 2));
    c.drawRRect(
      pill.deflate(.6),
      p
        ..strokeWidth = .85
        ..shader = const LinearGradient(
          colors: [
            Color(0x1fffffff),
            Color(0x05ffffff),
            Color(0x23ffffff),
            Color(0x98ffffff),
            Color(0xfffffbe1),
            Color(0x45ffffff),
            Color(0x24ffffff),
          ],
          stops: [0, .17, .34, .55, .76, .94, 1],
        ).createShader(rect),
    );
    c.restore();
    _reflect(c, size, pill, pose.lamp - origin, pose.power);
  }

  @override
  bool shouldRepaint(GlassLens old) =>
      old.day != day ||
      old.fluted != fluted ||
      old.scanning != scanning ||
      old.pose != pose ||
      old.origin != origin ||
      old.plate != plate ||
      old.tone != tone ||
      old.confirmation != confirmation;
}

class GlassButton extends StatelessWidget {
  const GlassButton({
    super.key,
    required this.onPressed,
    required this.label,
    required this.icon,
    required this.progress,
    this.compact = false,
    this.tone = ConfirmationTone.locked,
    this.confirmation,
  });
  final VoidCallback? onPressed;
  final String label;
  final IconData icon;
  final double progress;
  final bool compact;
  final ConfirmationTone tone;
  final double? confirmation;

  @override
  Widget build(BuildContext context) => GlassMotion(
    fill: progress,
    builder: (pose) {
      final dy = 2 * pose.press;
      final day = context.finish.day;
      final type = day ? context.finish.text : glassInk;
      final inset = compact ? 5.0 : 8.0;
      final scale =
          1 -
          .026 * pose.press +
          (confirmation == null ? 0 : .016 * math.exp(-confirmation! * 6));
      final button = TextButton.icon(
        onPressed: onPressed,
        style:
            TextButton.styleFrom(
              foregroundColor: type,
              disabledForegroundColor: confirmation == null ? type : tone.ink,
              textStyle: const TextStyle(
                fontFamily: 'Roboto',
                fontSize: 18,
                fontWeight: FontWeight.w700,
              ),
            ).copyWith(
              overlayColor: const WidgetStatePropertyAll(Colors.transparent),
            ),
        icon: Icon(icon, size: 22),
        label: FittedBox(fit: BoxFit.scaleDown, child: Text(label)),
      );
      return CustomPaint(
        painter: GlassBed(day: day, pose: pose),
        child: SizedBox(
          height: compact ? 68 : glassHeight,
          width: double.infinity,
          child: Padding(
            padding: EdgeInsets.all(inset),
            child: Transform.translate(
              offset: Offset(0, dy),
              child: Transform.scale(
                scale: scale,
                child: CustomPaint(
                  painter: GlassLens(
                    pose: pose,
                    day: day,
                    origin: Offset(inset, inset + dy),
                    tone: tone,
                    confirmation: confirmation,
                  ),
                  child: pose.fill == 0 || confirmation != null
                      ? button
                      : ShaderMask(
                          blendMode: BlendMode.srcIn,
                          shaderCallback: (bounds) => LinearGradient(
                            colors: [const Color(0xff28180c), type],
                            stops: [pose.fill, pose.fill],
                          ).createShader(bounds),
                          child: button,
                        ),
                ),
              ),
            ),
          ),
        ),
      );
    },
  );
}

/// Keep the same liquid spring mounted through verification. Only a failed
/// command drains the button. A full lens fades into the next control.
class GlassConfirmation extends StatefulWidget {
  const GlassConfirmation({
    super.key,
    required this.child,
    required this.verified,
    this.succeeded = true,
    this.light,
    required this.busy,
  });
  final Widget child;
  final bool? verified;
  final bool succeeded;
  final Color? light;
  final bool busy;

  @override
  State<GlassConfirmation> createState() => _GlassConfirmationState();
}

class _GlassConfirmationState extends State<GlassConfirmation>
    with SingleTickerProviderStateMixin {
  late final AnimationController _flash = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 960),
    value: 1,
  );
  int _generation = 0;
  bool _finishWave = false;

  @override
  void didUpdateWidget(GlassConfirmation oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.busy || widget.verified == null || !widget.succeeded) {
      _flash.value = 1;
    } else if (oldWidget.busy || oldWidget.verified != widget.verified) {
      _finishWave = oldWidget.busy && oldWidget.child is GlassButton;
      _generation++;
      _flash.forward(from: 0);
    }
  }

  @override
  void dispose() {
    _flash.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: _flash,
    builder: (context, _) {
      final t = MediaQuery.disableAnimationsOf(context) ? 1.0 : _flash.value;
      final tone = widget.verified == false
          ? ConfirmationTone.unlocked
          : ConfirmationTone.locked;
      final age = t * .96 - (_finishWave ? .18 : 0);
      final incoming = const Interval(
        .73,
        1,
        curve: Curves.easeInOut,
      ).transform(t);
      final flash = age < 0 ? 0.0 : math.exp(-age * 2.9);
      final glow = age < 0 ? 0.0 : (1 - incoming) * (.32 + .68 * flash);
      // The glow has its own paint bounds outside the fixed 96 dp track.
      // Both controls keep the same hit target, including during the fade.
      return Stack(
        clipBehavior: Clip.none,
        fit: StackFit.passthrough,
        children: [
          Positioned.fill(
            left: -24,
            top: -24,
            right: -24,
            bottom: -24,
            child: IgnorePointer(
              child: CustomPaint(painter: GlassHalo(glow, tone)),
            ),
          ),
          if (t < 1)
            Opacity(
              key: ValueKey(_generation - 1),
              opacity: 1 - incoming,
              child: GlassButton(
                onPressed: null,
                icon: Icons.check_rounded,
                label: widget.verified == true ? 'Locked' : 'Unlocked',
                progress: 1,
                tone: tone,
                confirmation: age < 0 ? null : age,
              ),
            ),
          // Keep the arriving handle mounted from its first frame. Recreating
          // it in a second stack slot restarts its spring and flashes the lens.
          if (incoming > 0)
            Opacity(
              key: ValueKey(_generation),
              opacity: incoming,
              child: widget.child,
            ),
          if (widget.light != null && incoming > 0)
            Positioned.fill(
              child: IgnorePointer(
                child: CustomPaint(
                  painter: InnerLight(
                    widget.light!,
                    incoming * (widget.busy ? 1 : .77),
                    context.finish.day,
                  ),
                ),
              ),
            ),
        ],
      );
    },
  );
}

class GlassHalo extends CustomPainter {
  const GlassHalo(this.glow, this.tone);
  final ConfirmationTone tone;
  final double glow;

  @override
  void paint(Canvas canvas, Size size) {
    final track = (Offset.zero & size).deflate(24);
    final pill = RRect.fromRectAndRadius(
      track,
      Radius.circular(track.height / 2),
    );
    void shine(Color color, double intensity) {
      final paint = Paint()..style = PaintingStyle.stroke;
      canvas.drawRRect(
        pill,
        paint
          ..strokeWidth = 12
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 10)
          ..color = color.withValues(alpha: .78 * intensity),
      );
      canvas.drawRRect(
        pill.inflate(.65),
        paint
          ..strokeWidth = 3
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4)
          ..color = color.withValues(alpha: .86 * intensity),
      );
      canvas.drawRRect(
        pill.inflate(.6),
        paint
          ..strokeWidth = 1.25
          ..maskFilter = null
          ..color = color.withValues(alpha: intensity),
      );
    }

    if (glow > 0) shine(tone.glow, glow);
  }

  @override
  bool shouldRepaint(GlassHalo old) => old.tone != tone || old.glow != glow;
}

/// Recessed strip under the lower bevel. All light, including blur, stays inside.
class InnerLight extends CustomPainter {
  const InnerLight(this.color, this.power, this.day);
  final Color color;
  final double power;
  final bool day;
  @override
  void paint(Canvas canvas, Size size) {
    final bounds = Offset.zero & size;
    final track = RRect.fromRectAndRadius(
      bounds,
      Radius.circular(size.height / 2),
    );
    final tint = day ? Color.lerp(color, Colors.black, .23)! : color;
    canvas.save();
    canvas.clipRRect(track.deflate(1));
    final lip = track.deflate(5);
    void light(double width, double blur, double strength, Color hue) {
      final p = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = width
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            hue.withValues(alpha: 0),
            hue.withValues(alpha: strength * power * .35),
            hue.withValues(alpha: strength * power),
          ],
          stops: const [.58, .86, 1],
        ).createShader(bounds);
      if (blur > 0) p.maskFilter = MaskFilter.blur(BlurStyle.normal, blur);
      canvas.drawRRect(lip, p);
    }

    light(25, 13, .47, tint);
    light(7, 4, .66, tint);
    light(1.65, 0, .97, Color.lerp(tint, Colors.white, day ? 0 : .45)!);
    canvas.restore();
  }

  @override
  bool shouldRepaint(InnerLight old) =>
      old.color != color || old.power != power || old.day != day;
}
