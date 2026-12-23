import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../appearance.dart';
import '../controls/dashboard.dart';
import '../controls/look.dart';
import '../controls/mark.dart';
import '../controls/skin.dart';
import '../controls/slab.dart';
import '../glass_motion.dart';
import '../readings.dart' show Reading;
import '../scooter.dart';
import 'look.dart';
import 'stage.dart';

class GlassSkin extends Skin {
  const GlassSkin({bool day = false}) : super(day ? _daylight : _night);
  static const _night = Palette(
    floor: Color(0xff0a1114),
    base: Color(0xff070c0e),
    surface: Color(0xff141c1f),
    text: Color(0xffedf4f5),
    secondary: Color(0xff93a5ab),
    accent: Color(0xffffb27c),
    rule: Color(0x1fb9d6df),
  );
  static const _daylight = Palette(
    day: true,
    floor: Color(0xffd2dbdd),
    base: Color(0xffe9eeed),
    surface: Color(0xfff6f9f8),
    text: Color(0xff14211f),
    secondary: Color(0xff4b5e63),
    accent: Color(0xffa93a0b),
    rule: Color(0x26304a52),
  );

  @override
  Color light(bool? locked) => locked == false
      ? (day ? const Color(0xfff0601c) : const Color(0xffff8a45))
      : (day ? const Color(0xff2b7a94) : const Color(0xff7fc0d6));

  @override
  Future<Glass2> load(ThemeAssets? previous) => Glass2.load(day, previous);

  @override
  Widget background(BuildContext context, Widget child) {
    final finish = context.finish;
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: finish.day
              ? [const Color(0xffeff3f2), finish.base, finish.floor]
              : [
                  const Color(0xff05080a),
                  const Color(0xff0a1215),
                  finish.floor,
                ],
          stops: const [0, .62, 1],
        ),
      ),
      child: child,
    );
  }

  @override
  Widget panel(
    BuildContext context,
    Dashboard d,
    ValueNotifier<double> drag,
    double width,
    double height,
  ) => scooterPicture(
    width,
    height,
    type: _Readout(d),
    scooter: (feather) => _scooter(d, drag, feather, false),
  );

  @override
  Widget welcome(
    BuildContext context,
    Dashboard d,
    ValueNotifier<double> drag,
    bool feather,
  ) => _scooter(d, drag, feather, true);

  Widget _scooter(
    Dashboard d,
    ValueNotifier<double> drag,
    bool feather,
    bool idle,
  ) => Positioned.fill(
    child: IgnorePointer(
      child: Stage(
        locked: d.data?.locked,
        battery: d.data?.battery,
        charging: d.stats.charging == true,
        searching: d.busy && d.readingStatus,
        idle: idle,
        drag: drag,
        feather: feather,
      ),
    ),
  );

  @override
  Widget keyPicture(BuildContext context, Dashboard d) => Positioned(
    right: -2,
    top: 2,
    width: 166,
    height: 166 * 480 / 390,
    child: ExcludeSemantics(
      child: StagePicture(
        day: day,
        unlocked: d.data?.locked == false,
        battery: d.data?.battery,
      ),
    ),
  );

  @override
  CustomPainter logo(BuildContext context, bool front, double progress) =>
      KeyLine(day: day, front: front, progress: progress);

  @override
  CustomPainter rocker(BuildContext context, GlassPose pose, Color? tint) =>
      _RockerPainter(context.finish, pose, tint ?? light(false));

  @override
  Widget slab(
    BuildContext context,
    Slab widget,
    GlassPose pose,
    Widget content,
  ) {
    final finish = context.finish;
    final body = GlassPaint(
      Glass2.of(context).slab,
      (shader) => CustomPaint(
        painter: _SlabPainter(
          shader,
          finish,
          pose,
          widget.radius,
          widget.tint ?? light(true),
          widget.energy,
          widget.lamp,
          widget.raised,
          widget.selected,
        ),
        child: content,
      ),
    );
    if (!widget.frosted) return body;
    return Stack(
      children: [
        Positioned.fill(
          child: ClipRRect(
            borderRadius: BorderRadius.circular(widget.radius),
            child: BackdropFilter(
              filter: ui.ImageFilter.blur(sigmaX: 14, sigmaY: 14),
              child: const SizedBox.expand(),
            ),
          ),
        ),
        body,
      ],
    );
  }

  @override
  ({double center, Widget track, CustomPainter? halo}) latch(
    BuildContext context,
    LatchFrame frame,
  ) {
    final LatchFrame(
      :size,
      :pose,
      :handle,
      :wide,
      :press,
      :travel,
      :inset,
      :label,
      :light,
      :hint,
      :flash,
      :target,
      :slid,
      :glow,
      :phase,
      :fade,
      :trail,
    ) = frame;
    final spread = pose.fill;
    final flashColor = this.light(frame.locked);
    final speed = (pose.speed * .03).clamp(0.0, .18);
    final squash = 1 + .05 * press - speed * .5;
    final w = ui.lerpDouble(
      handle.width *
          (wide ? 1 + .018 * press + speed * .45 : 1 + .05 * press + speed),
      size.width - 2 * inset,
      spread,
    )!;
    final h = handle.height * squash;
    final x = ui.lerpDouble(
      inset + handle.width / 2 + travel * pose.position,
      size.width / 2,
      spread,
    )!;

    return (
      center: x,
      halo: flash > 0 ? LatchHalo(flash, flashColor, day) : null,
      track: GlassPaint(
        Glass2.of(context).latch,
        (shader) => CustomPaint(
          painter: _LatchPainter(
            shader: shader,
            label: label,
            values: [
              size.width,
              size.height,
              x,
              size.height / 2 + 1.5 * press,
              w,
              h,
              day ? 1 : 0,
              ...rgb(flash > 0 ? flashColor : light),
              ...rgb(hint),
              flash > 0 ? math.max(trail, flash) : trail,
              target == true && slid == 0 ? 1 : 0,
              glow,
              phase,
              fade * (1 - spread) * (1 - .7 * slid),
              pose.lamp.dx,
              pose.lamp.dy,
              pose.power,
              flash,
              0,
              // The large Lock button counts as wide until it has shrunk.
              wide ? 1 : spread,
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget choice(BuildContext context, ChoiceFrame frame, Widget child) {
    final ChoiceFrame(:size, :pose, :cell, :inset, :label) = frame;
    final speed = (pose.speed * .02).clamp(0.0, .09);
    final w = cell * (1 + .02 * pose.press + speed);
    final h =
        (size.height - 2 * inset) * (1 + .05 * pose.press - speed) * pose.fill;
    return GlassPaint(
      Glass2.of(context).latch,
      (shader) => CustomPaint(
        size: size,
        painter: _LatchPainter(
          shader: shader,
          label: label,
          values: [
            size.width,
            size.height,
            pose.fill < .05 ? -999 : inset + cell * (.5 + pose.position),
            size.height / 2,
            w * pose.fill,
            h,
            day ? 1 : 0,
            ...rgb(light(true)),
            ...rgb(light(true)),
            0,
            0,
            .25,
            -1,
            1,
            pose.lamp.dx,
            pose.lamp.dy,
            pose.power,
            0,
            1,
            1,
          ],
        ),
        child: child,
      ),
    );
  }
}

class _LatchPainter extends CustomPainter {
  const _LatchPainter({
    required this.shader,
    required this.label,
    required this.values,
  });
  final ui.FragmentShader shader;
  final ui.Image label;
  final List<double> values;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    shader
      ..floats(values)
      ..setImageSampler(0, label);
    canvas.drawRect(rect, Paint()..shader = shader);
  }

  @override
  bool shouldRepaint(_LatchPainter old) => true;
}

/// Light leaving the latch after the scooter confirms.
class LatchHalo extends CustomPainter {
  const LatchHalo(this.power, this.color, this.day);
  final double power;
  final Color color;
  final bool day;

  @override
  void paint(Canvas canvas, Size size) {
    final track = (Offset.zero & size).deflate(40);
    final pill = RRect.fromRectAndRadius(
      track,
      Radius.circular(track.height / 2),
    );
    final p = Paint()..style = PaintingStyle.stroke;
    for (final (width, blur, alpha) in [
      (26.0, 20.0, .55),
      (9.0, 7.0, .60),
      (1.5, 0.0, .90),
    ]) {
      p
        ..strokeWidth = width
        ..maskFilter = blur == 0
            ? null
            : MaskFilter.blur(BlurStyle.normal, blur)
        ..color = color.withValues(alpha: alpha * power * (day ? .7 : 1));
      canvas.drawRRect(pill, p);
    }
  }

  @override
  bool shouldRepaint(LatchHalo old) => old.power != power || old.color != color;
}

class _SlabPainter extends CustomPainter {
  const _SlabPainter(
    this.shader,
    this.finish,
    this.pose,
    this.radius,
    this.tint,
    this.energy,
    this.lamp,
    this.raised,
    this.selected,
  );
  final ui.FragmentShader shader;
  final Finish finish;
  final GlassPose pose;
  final double radius, energy;
  final Color tint;
  final Offset lamp;
  final bool raised, selected;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final shape = RRect.fromRectAndRadius(
      rect,
      Radius.circular(radius.clamp(0, size.shortestSide / 2)),
    );
    final paint = Paint();
    if (finish.day || raised) {
      canvas.save();
      canvas.clipPath(
        Path()
          ..fillType = PathFillType.evenOdd
          ..addRect(rect.inflate(40))
          ..addRRect(shape),
      );
      canvas.drawRRect(
        shape.shift(Offset(0, raised ? 4 : 7)),
        paint
          ..color = finish.day
              ? const Color(0x1f1d3a42)
              : const Color(0x66000000)
          ..maskFilter = MaskFilter.blur(BlurStyle.normal, raised ? 6 : 12),
      );
      canvas.restore();
      paint.maskFilter = null;
    }
    shader.floats([
      size.width,
      size.height,
      radius,
      finish.day ? 1 : 0,
      size.width * lamp.dx,
      lamp.dy,
      ...rgb(tint),
      energy,
      pose.lamp.dx,
      pose.lamp.dy,
      pose.power,
      raised ? 1 : 0,
    ]);
    canvas.drawRect(rect, paint..shader = shader);
    if (selected) {
      canvas.drawRRect(
        shape.deflate(.9),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.8
          ..color = finish.accent,
      );
    }
  }

  @override
  bool shouldRepaint(_SlabPainter old) =>
      old.finish != finish ||
      old.pose != pose ||
      old.radius != radius ||
      old.tint != tint ||
      old.energy != energy ||
      old.lamp != lamp ||
      old.selected != selected;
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

/// Status, battery, odometer and range, set in the frame of the scooter.
class _Readout extends StatelessWidget {
  const _Readout(this.d);
  final Dashboard d;

  @override
  Widget build(BuildContext context) {
    final f = context.finish;
    final data = d.data;
    final locked = data?.locked;
    final still = MediaQuery.disableAnimationsOf(context);
    final time = d.updated == null
        ? ''
        : TimeOfDay.fromDateTime(d.updated!).format(context);
    final low = data?.battery != null && data!.battery! <= 15;
    return Stack(
      children: [
        Positioned(
          left: 22,
          top: 20,
          width: 188,
          child: Semantics(
            liveRegion: true,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                TweenAnimationBuilder<double>(
                  key: ValueKey(locked),
                  tween: Tween(begin: 0, end: 1),
                  duration: Duration(milliseconds: still ? 0 : 420),
                  curve: Curves.easeOutCubic,
                  builder: (_, t, _) => FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: Text(
                      locked == null
                          ? (d.busy ? 'Connecting' : 'Unknown')
                          : locked
                          ? 'Locked'
                          : 'Unlocked',
                      maxLines: 1,
                      // The word settles into its width, like a lens focusing.
                      style: mona(
                        37,
                        weight: 520,
                        width: 92 + 20 * t,
                        spacing: -.7,
                        height: 1.15,
                        color: f.text.withValues(alpha: t),
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  d.progress ??
                      (d.demo
                          ? 'Simulated motor'
                          : locked == null
                          ? 'Tap Reconnect'
                          : 'Checked $time'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: mona(13.5, weight: 430, color: f.secondary),
                ),
              ],
            ),
          ),
        ),
        Positioned(
          left: 22,
          top: 146,
          width: 230,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (d.range != null)
                FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.baseline,
                    textBaseline: TextBaseline.alphabetic,
                    children: [
                      Reading(
                        d.range!.toStringAsFixed(1),
                        style: mona(
                          82,
                          weight: 300,
                          width: 100,
                          spacing: -3,
                          height: 1,
                          color: f.text,
                        ),
                      ),
                      const SizedBox(width: 9),
                      Text(
                        'km',
                        style: mona(19, weight: 460, color: f.secondary),
                      ),
                    ],
                  ),
                ),
              const SizedBox(height: 10),
              if (data?.battery != null || data?.total != null)
                Padding(
                  padding: const EdgeInsets.only(left: 3),
                  child: Row(
                    children: [
                      if (d.stats.charging == true) ...[
                        CustomPaint(
                          size: const Size(9, 15),
                          painter: Bolt(f.text),
                        ),
                        const SizedBox(width: 5),
                      ],
                      if (data?.battery != null)
                        Reading(
                          '${data!.battery}%',
                          style: mona(
                            17,
                            weight: 600,
                            color: low ? f.danger : f.text,
                          ),
                        ),
                      const SizedBox(width: 12),
                      if (data?.total != null) Drums(data!.total!),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}
