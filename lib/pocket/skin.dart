import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../controls/skin.dart';
import '../controls/slab.dart';
import '../glass_motion.dart';
import '../scooter.dart';
import 'controls.dart';
import 'display.dart';
import 'panel.dart';
import 'sprite.dart';

class PocketSkin extends Skin {
  const PocketSkin()
    : super(
        const Palette(
          day: true,
          base: lcd,
          surface: lcd,
          floor: lcd,
          text: ink,
          accent: ink,
          secondary: Color(0xff2b4837),
          rule: Color(0x80354b37),
        ),
      );

  @override
  Future<PocketParts> load(ThemeAssets? previous) => PocketParts.load();

  @override
  bool get hasRestingLight => false;
  @override
  double get metricsOffset => 2;
  @override
  double get noteInset => 16;
  @override
  double get headerPadding => 6;
  @override
  Widget get headerDivider => Center(
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 480),
      child: Builder(
        builder: (context) => Padding(
          padding: EdgeInsets.fromLTRB(
            11,
            MediaQuery.orientationOf(context) == Orientation.landscape ? 0 : 15,
            11,
            0,
          ),
          child: const CustomPaint(
            size: Size(double.infinity, 2.5),
            painter: PocketRule(),
          ),
        ),
      ),
    ),
  );

  @override
  Widget background(BuildContext context, Widget child) => ColoredBox(
    color: lcd,
    child: CustomPaint(
      foregroundPainter: DotGrid(PocketParts.of(context).grid),
      child: child,
    ),
  );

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
      width: math.min(width, landscape ? 720 : 480),
      height: math.max(height, landscape ? 106 : 252),
      child: PocketPanel(d, landscape: landscape),
    );
  }

  @override
  Widget welcome(
    BuildContext context,
    Dashboard d,
    ValueNotifier<double> drag,
    bool feather,
  ) => Positioned(
    right: 18,
    bottom: 13,
    width: 286,
    height: 286 * PocketParts.heightRatio,
    child: CustomPaint(painter: PocketScooter(PocketParts.of(context))),
  );

  @override
  Widget keyPicture(BuildContext context, Dashboard d) => Positioned(
    right: 12,
    bottom: 14,
    width: 144,
    height: 144 * PocketParts.heightRatio,
    child: CustomPaint(painter: PocketScooter(PocketParts.of(context))),
  );

  @override
  TextStyle brandStyle(BuildContext context) => pixels(23.5).copyWith(
    letterSpacing: .55,
    shadows: const [
      Shadow(color: ink, offset: Offset(.8, 0)),
      Shadow(color: ink, offset: Offset(.5, .6)),
      Shadow(color: echo, offset: Offset(1, 1)),
    ],
  );
  @override
  double get markSize => 32;
  @override
  CustomPainter logo(BuildContext context, bool front, double progress) =>
      PocketMark(front, progress);
  @override
  Widget headerIcon(BuildContext context, IconData icon) => CustomPaint(
    size: const Size.square(23),
    painter: PocketIcon(icon == Icons.refresh_rounded),
  );

  @override
  String get controlsFont => 'Pocket';
  @override
  double get latchMargin => 12;
  @override
  double get latchLead => 50;
  @override
  TextStyle get latchStyle => pixels(25, lcd);
  @override
  CustomPainter padlock(BuildContext context, double open) => PocketLock(open);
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
      track: CustomPaint(painter: PocketTrack(frame, center)),
    );
  }

  @override
  Widget slab(BuildContext context, Slab slab, GlassPose pose, Widget child) =>
      CustomPaint(painter: PocketSlab(slab, pose), child: child);
  @override
  CustomPainter rocker(BuildContext context, GlassPose pose, Color? tint) =>
      PocketRocker(pose);
  @override
  Widget choice(BuildContext context, ChoiceFrame frame, Widget child) =>
      CustomPaint(painter: PocketChoice(frame), child: child);
}
