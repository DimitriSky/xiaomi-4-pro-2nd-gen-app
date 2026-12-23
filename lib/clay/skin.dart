import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../controls/skin.dart';
import '../controls/slab.dart';
import '../glass_motion.dart';
import '../scooter.dart';
import 'controls.dart';
import 'material.dart';
import 'panel.dart';

class ClaySkin extends Skin {
  const ClaySkin()
    : super(
        const Palette(
          day: true,
          base: Color(0xffded3cf),
          surface: Color(0xfff6ece5),
          text: Color(0xff2e2553),
          secondary: Color(0xff554962),
          accent: Color(0xff593f83),
          rule: Color(0x332e2553),
        ),
      );

  @override
  Future<ClayParts> load(ThemeAssets? previous) => ClayParts.load();

  @override
  bool get hasRestingLight => false;
  @override
  double get metricsOffset => 3;
  @override
  double get headerPadding => 8;

  @override
  Widget dashboard(BuildContext context, Dashboard d, Widget child) =>
      ListenableBuilder(
        listenable: d,
        child: child,
        builder: (context, child) => TweenAnimationBuilder<double>(
          tween: Tween(end: d.data?.locked == false ? 1 : 0),
          duration: Duration(
            milliseconds: MediaQuery.disableAnimationsOf(context) ? 0 : 450,
          ),
          curve: Curves.easeInOutCubic,
          child: child,
          builder: (context, t, child) => ClayTone(
            t,
            child: CustomPaint(
              painter: ClayWall(ClayParts.of(context), t),
              child: child,
            ),
          ),
        ),
      );

  @override
  Widget background(BuildContext context, Widget child) =>
      CustomPaint(painter: ClayWall(ClayParts.of(context), 0), child: child);

  @override
  CustomPainter footer(BuildContext context) =>
      ClayWall(ClayParts.of(context), ClayTone.of(context), footer: true);

  @override
  Widget panel(
    BuildContext context,
    Dashboard d,
    ValueNotifier<double> drag,
    double width,
    double height,
  ) {
    final landscape =
        MediaQuery.orientationOf(context) == Orientation.landscape &&
        height < 410;
    return SizedBox(
      width: math.min(landscape ? 640 : 480, width),
      height: math.max(landscape ? 124 : 282, height),
      child: ClayPanel(d, landscape: landscape),
    );
  }

  @override
  Widget welcome(
    BuildContext context,
    Dashboard d,
    ValueNotifier<double> drag,
    bool feather,
  ) => Positioned(
    left: 28,
    bottom: 35,
    width: 334,
    height: 334 * 380 / 480,
    child: CustomPaint(painter: ClayScooter(ClayParts.of(context), 0)),
  );

  @override
  Widget keyPicture(BuildContext context, Dashboard d) => Positioned(
    right: 4,
    bottom: 10,
    width: 182,
    height: 182 * 380 / 480,
    child: CustomPaint(painter: ClayScooter(ClayParts.of(context), 0)),
  );

  @override
  TextStyle brandStyle(BuildContext context) =>
      rounded(26, ink(ClayTone.of(context)), weight: 640);
  @override
  double get markSize => 40;
  @override
  CustomPainter logo(BuildContext context, bool front, double progress) =>
      ClayMark(ClayTone.of(context), front, progress);
  @override
  Widget headerIcon(BuildContext context, IconData icon) {
    final color = ink(ClayTone.of(context));
    return icon == Icons.refresh_rounded
        ? CustomPaint(size: const Size.square(30), painter: ClayArrows(color))
        : Icon(Icons.settings_rounded, size: 33, color: color);
  }

  @override
  TextStyle get latchStyle => rounded(29, Colors.white, weight: 640);
  @override
  CustomPainter padlock(BuildContext context, double open) =>
      ClayLock(open, ClayTone.of(context));

  @override
  ({double center, Widget track, CustomPainter? halo}) latch(
    BuildContext context,
    LatchFrame frame,
  ) {
    final center = ui.lerpDouble(
      frame.inset +
          frame.handle.width / 2 +
          frame.travel * frame.pose.position.clamp(0, 1),
      frame.size.width / 2,
      frame.pose.fill,
    )!;
    return (
      center: center,
      halo: null,
      track: CustomPaint(
        painter: ClaySlot(
          ClayParts.of(context),
          ClayTone.of(context),
          frame,
          center,
        ),
      ),
    );
  }

  @override
  Widget slab(BuildContext context, Slab slab, GlassPose pose, Widget child) =>
      CustomPaint(
        painter: ClaySlab(
          ClayParts.of(context),
          ClayTone.of(context),
          slab,
          pose,
        ),
        child: child,
      );

  @override
  CustomPainter rocker(BuildContext context, GlassPose pose, Color? tint) =>
      ClayRocker(ClayParts.of(context), pose);

  @override
  Widget choice(BuildContext context, ChoiceFrame frame, Widget child) =>
      CustomPaint(
        painter: ClayChoice(ClayParts.of(context), frame),
        child: child,
      );
}
