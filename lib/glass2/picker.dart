import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../appearance.dart';
import '../art.dart';
import '../glass_motion.dart';
import '../instrument/parts.dart';
import 'latch.dart';
import 'look.dart';
import 'slab.dart';
import 'stage.dart';

/// The gutters scroll with the options, leaving the full viewport touchable.
class ThemeStrip extends StatelessWidget {
  const ThemeStrip({
    super.key,
    required this.inset,
    required this.minWidth,
    required this.child,
  });

  final EdgeInsets inset;
  final double minWidth;
  final Widget child;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      // A strip wider than the settings column stays centred on a big screen.
      final side = math.min(
        inset.left,
        math.max(20.0, (box.maxWidth - minWidth) / 2),
      );
      return SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        primary: false,
        clipBehavior: Clip.none,
        padding: inset.copyWith(left: side, right: side),
        child: SizedBox(
          width: math.max(box.maxWidth - 2 * side, minWidth),
          child: child,
        ),
      );
    },
  );
}

/// Small live pictures of each theme, with day and night underneath.
class ThemePicker extends StatelessWidget {
  const ThemePicker({
    super.key,
    required this.inset,
    required this.value,
    required this.onChanged,
  });
  final EdgeInsets inset;
  final Finish value;
  final ValueChanged<Finish> onChanged;

  @override
  Widget build(BuildContext context) {
    final f = context.finish;
    // Instrument has one look. Like Original, it leads back to night.
    final day = value.day && !value.steel;
    final options = [
      ('Glass v2', day ? Finish.day2 : Finish.night2),
      ('Instrument', Finish.instrument),
      ('Glass', day ? Finish.light : Finish.dark),
      ('Original', Finish.original),
    ];
    const gap = 10.0;
    const cardWidth = 132.0;
    return Column(
      children: [
        ThemeStrip(
          inset: inset,
          minWidth: cardWidth * options.length + gap * (options.length - 1),
          child: Row(
            children: [
              for (final (i, (name, option)) in options.indexed) ...[
                if (i > 0) const SizedBox(width: gap),
                Expanded(
                  child: Semantics(
                    button: true,
                    selected: option == value,
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: () => onChanged(option),
                      child: Slab(
                        radius: 22,
                        selected: option == value,
                        padding: const EdgeInsets.all(6),
                        child: Column(
                          children: [
                            ClipRRect(
                              borderRadius: BorderRadius.circular(17),
                              child: AspectRatio(
                                aspectRatio: .92,
                                child: ExcludeSemantics(
                                  child: _Thumbnail(option),
                                ),
                              ),
                            ),
                            const SizedBox(height: 8),
                            FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Text(
                                name,
                                style: mona(
                                  13.5,
                                  weight: option == value ? 620 : 480,
                                  color: option == value ? f.text : f.secondary,
                                ),
                              ),
                            ),
                            const SizedBox(height: 5),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 10),
        Padding(
          padding: inset,
          child: Choice(
            options: const [
              (Finish.night2, 'Night', Icons.nightlight_round),
              (Finish.day2, 'Day', Icons.wb_sunny_rounded),
            ],
            value: value,
            onChanged: onChanged,
          ),
        ),
      ],
    );
  }
}

class _Thumbnail extends StatefulWidget {
  const _Thumbnail(this.finish);
  final Finish finish;
  @override
  State<_Thumbnail> createState() => _ThumbnailState();
}

class _ThumbnailState extends State<_Thumbnail> {
  final _shader = Glass2.instance?.stage.fragmentShader();
  @override
  void dispose() {
    _shader?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      CustomPaint(painter: _ThumbnailPainter(widget.finish, _shader));
}

class _ThumbnailPainter extends CustomPainter {
  const _ThumbnailPainter(this.finish, this.shader);
  final Finish finish;
  final ui.FragmentShader? shader;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    if (finish.steel) {
      const SteelPlate().paint(canvas, size);
      final w = size.width * .82, h = w * 318 / 372;
      Machined.draw(
        canvas,
        'scooter',
        Rect.fromLTWH(size.width * .08, size.height * .725 - h, w, h),
      );
      final slot = Rect.fromLTWH(
        size.width * .10,
        size.height * .77,
        size.width * .80,
        size.height * .155,
      );
      Machined.strip(canvas, 'slot84on', slot);
      final knob = slot.height * .84;
      Machined.draw(
        canvas,
        'knob',
        Rect.fromCenter(
          center: Offset(slot.right - slot.height / 2, slot.center.dy),
          width: knob,
          height: knob,
        ),
      );
      return;
    }
    canvas.drawRect(
      rect,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [finish.base, finish.v2 ? finish.floor : finish.surface],
        ).createShader(rect),
    );
    if (!finish.v2) {
      canvas.translate(size.width * .04, size.height * .12);
      ScooterArt(
        finish: finish,
        battery: 84,
        range: 19.1,
      ).paint(canvas, Size(size.width * .92, size.height * .76));
      return;
    }
    if (shader == null) return;
    final width = size.height * .99 * 390 / 480;
    canvas.translate((size.width - width) / 2 - size.width * .02, 0);
    paintStage(
      canvas,
      Size(width, size.height * .99),
      shader!,
      day: finish.day,
      feather: true,
    );
  }

  @override
  bool shouldRepaint(_ThumbnailPainter old) => old.finish != finish;
}

/// A switch that behaves like the motor latch, at the scale of a fingertip.
class Rocker extends StatelessWidget {
  const Rocker({super.key, required this.value, this.tint});
  final bool value;
  final Color? tint;

  @override
  Widget build(BuildContext context) {
    final f = context.finish;
    return GlassMotion(
      position: value ? 1 : 0,
      builder: (pose) => CustomPaint(
        size: const Size(54, 32),
        painter: f.steel
            ? SteelRocker(pose)
            : _RockerPainter(f, pose, tint ?? Glow.of(false, f.day)),
      ),
    );
  }
}

class _RockerPainter extends CustomPainter {
  const _RockerPainter(this.finish, this.pose, this.tint);
  final Finish finish;
  final GlassPose pose;
  final Color tint;

  @override
  void paint(Canvas canvas, Size size) {
    final day = finish.day;
    final rect = Offset.zero & size;
    final pill = RRect.fromRectAndRadius(rect, const Radius.circular(16));
    final on = pose.position.clamp(0.0, 1.0);
    final p = Paint();
    canvas.drawRRect(
      pill,
      p..color = day ? const Color(0x3d34505a) : const Color(0xe0040709),
    );
    canvas.drawRRect(
      pill,
      p
        ..color = Colors.white
        ..shader = LinearGradient(
          colors: [
            tint.withValues(alpha: .30 * on),
            tint.withValues(alpha: (day ? .95 : .85) * on),
          ],
        ).createShader(rect),
    );
    canvas.drawRRect(
      pill.deflate(.5),
      p
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: day
              ? const [Color(0x40304a52), Color(0xccffffff)]
              : const [Color(0x00ffffff), Color(0x47cfe6ec)],
        ).createShader(rect),
    );
    final center = Offset(16 + 22 * pose.position, 16);
    final lens = Rect.fromCenter(
      center: center,
      width: 26 * (1 + .08 * pose.press),
      height: 26 * (1 - .03 * pose.press),
    );
    canvas.drawOval(
      lens.shift(const Offset(0, 1.5)),
      Paint()
        ..color = day ? const Color(0x4d1d3a42) : const Color(0x99000000)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 2.5),
    );
    canvas.drawOval(
      lens,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: day
              ? const [Colors.white, Color(0xffdfe7e8)]
              : const [Color(0xffe9f3f5), Color(0xff8ea3aa)],
        ).createShader(lens),
    );
    // Channel light pooled under the lens.
    canvas.drawArc(
      lens.deflate(2.2),
      .5,
      2.14,
      false,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.4
        ..strokeCap = StrokeCap.round
        ..color = tint.withValues(alpha: .75 * on)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 1.6),
    );
  }

  @override
  bool shouldRepaint(_RockerPainter old) =>
      old.finish != finish || old.pose != pose || old.tint != tint;
}
