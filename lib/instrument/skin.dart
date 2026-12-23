import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../controls/mark.dart';
import '../controls/skin.dart';
import '../controls/slab.dart';
import '../glass_motion.dart';
import '../scooter.dart';
import 'panel.dart';
import 'parts.dart';

class InstrumentSkin extends Skin {
  const InstrumentSkin()
    : super(
        const Palette(
          day: true,
          floor: Color(0xffc3c0ba),
          base: Color(0xffcac7c1),
          surface: Color(0xffd8d5cf),
          text: Color(0xff161615),
          secondary: Color(0xff403e39),
          accent: Color(0xff8a300a),
          rule: Color(0x38201d18),
        ),
      );

  @override
  Future<Machined> load(ThemeAssets? previous) => Machined.load();

  @override
  Color light(bool? locked) => signal;

  @override
  bool get hasRestingLight => false;
  @override
  double get headerPadding => 12;
  @override
  Widget get headerDivider => const Seam();
  @override
  double get metricsOffset => 6;
  @override
  CustomPainter footer(BuildContext context) =>
      SteelPlate(Machined.of(context), shade: false);

  @override
  Widget background(BuildContext context, Widget child) =>
      CustomPaint(painter: SteelPlate(Machined.of(context)), child: child);

  @override
  Widget panel(
    BuildContext context,
    Dashboard d,
    ValueNotifier<double> drag,
    double width,
    double height,
  ) => SizedBox(
    height: math.max(300, height),
    width: math.min(width, 480),
    child: InstrumentPanel(d, drag: drag),
  );

  @override
  Widget welcome(
    BuildContext context,
    Dashboard d,
    ValueNotifier<double> drag,
    bool feather,
  ) => Positioned(
    left: 46,
    bottom: 40,
    width: 330,
    height: 330 / SteelScooter.size.aspectRatio,
    child: CustomPaint(painter: SteelScooter(Machined.of(context))),
  );

  @override
  Widget keyPicture(BuildContext context, Dashboard d) => Positioned(
    right: 6,
    bottom: 8,
    width: 180,
    height: 180 / SteelScooter.size.aspectRatio,
    child: CustomPaint(painter: SteelScooter(Machined.of(context))),
  );

  @override
  CustomPainter logo(BuildContext context, bool front, double progress) =>
      KeyLine(
        day: day,
        front: front,
        progress: progress,
        ink: steelInk,
        dotColor: signal,
      );

  @override
  CustomPainter rocker(BuildContext context, GlassPose pose, Color? tint) =>
      SteelRocker(Machined.of(context), pose);

  @override
  Widget slab(BuildContext context, Slab slab, GlassPose pose, Widget child) =>
      CustomPaint(
        painter: _SteelSlab(
          Machined.of(context),
          slab,
          pose,
          slab.tint == alarm,
        ),
        child: child,
      );

  @override
  ({double center, Widget track, CustomPainter? halo}) latch(
    BuildContext context,
    LatchFrame frame,
  ) {
    final LatchFrame(
      :inset,
      :size,
      :handle,
      :travel,
      :pose,
      :locked,
      :searching,
    ) = frame;
    final spread = pose.fill;
    // Metal does not give. The knob stops at the ends of its slot.
    final knob = ui.lerpDouble(
      inset + handle.width / 2 + travel * pose.position.clamp(0.0, 1.0),
      size.width / 2,
      spread,
    )!;
    return (
      center: knob,
      halo: null,
      track: CustomPaint(
        painter: SteelLatch(
          Machined.of(context),
          x: knob,
          width: ui.lerpDouble(handle.width, size.width - 2 * inset, spread)!,
          // Nothing is known to be on until the scooter says so.
          open: locked == null || (searching && spread > 0)
              ? 0
              : spread > 0
              ? spread
              : pose.position * 14,
          label: frame.label,
          ink: frame.fade * (1 - spread),
          flash: locked == false ? frame.flash : 0,
          phase: frame.phase,
          press: frame.press,
        ),
      ),
    );
  }

  @override
  Widget choice(BuildContext context, ChoiceFrame frame, Widget child) {
    final (:size, :pose, :cell, :inset, :label, :count) = frame;
    return CustomPaint(
      size: size,
      painter: SteelChoice(
        Machined.of(context),
        x:
            inset +
            1 +
            cell * (.5 + pose.position.clamp(0.0, count - 1.0)) -
            (pose.position / math.max(1, count - 1)).clamp(0.0, 1.0) * 2,
        width: cell - 2,
        shown: pose.fill,
        label: label,
      ),
      child: child,
    );
  }
}

class _SteelSlab extends CustomPainter {
  const _SteelSlab(this.parts, this.slab, this.pose, this.alarm);
  final bool alarm;
  final Machined parts;
  final Slab slab;
  final GlassPose pose;

  @override
  void paint(Canvas canvas, Size size) {
    paintSteelSlab(
      parts,
      canvas,
      size,
      radius: slab.radius,
      raised: slab.raised,
      pose: pose,
      alarm: alarm,
    );
    if (slab.selected) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          (Offset.zero & size).deflate(.9),
          Radius.circular(math.min(slab.radius, 18)),
        ),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.8
          ..color = signal,
      );
    }
  }

  @override
  bool shouldRepaint(_SteelSlab old) =>
      old.pose != pose ||
      old.slab.radius != slab.radius ||
      old.slab.selected != slab.selected ||
      old.slab.raised != slab.raised ||
      old.alarm != alarm;
}
