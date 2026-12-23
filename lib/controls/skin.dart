import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../glass_motion.dart';
import '../scooter.dart';
import 'slab.dart';

class Palette {
  const Palette({
    required this.base,
    required this.surface,
    required this.text,
    required this.secondary,
    required this.accent,
    required this.rule,
    this.floor = Colors.transparent,
    this.day = false,
  });
  final Color base, surface, text, secondary, accent, rule, floor;
  final bool day;
}

/// A set of decoded images owned by one appearance. A variant can clone
/// handles to the images it shares with the previous one, without decoding
/// them again. Every handle belongs to exactly one set.
class ThemeAssets {
  ThemeAssets(this.images);
  final Map<String, ui.Image> images;

  static Future<Map<String, ui.Image>> decode(
    String directory,
    Iterable<String> names, {
    ThemeAssets? reuse,
  }) async {
    Future<ui.Image> image(String name) async {
      final existing = reuse?.images[name];
      if (existing != null) return existing.clone();
      final data = await rootBundle.load('assets/$directory/$name.webp');
      final codec = await ui.instantiateImageCodec(Uint8List.sublistView(data));
      try {
        return (await codec.getNextFrame()).image;
      } finally {
        codec.dispose();
      }
    }

    final decoded = await Future.wait(
      names.map(image),
      cleanUp: (i) => i.dispose(),
    );
    return Map.fromIterables(names, decoded);
  }

  void dispose() {
    for (final image in images.values) {
      image.dispose();
    }
    images.clear();
  }
}

/// Only drawing data crosses this boundary. Grip, hit testing, actions,
/// sounds and the slide threshold belong to the shared controls.
abstract class Skin {
  const Skin(this.colors);
  final Palette colors;
  bool get day => colors.day;
  Color light(bool? locked) =>
      locked == false ? colors.accent : colors.secondary;
  Color get alarm => const Color(0xffff4a3a);

  Future<ThemeAssets> load(ThemeAssets? previous);
  bool get hasRestingLight => true;
  double get headerPadding => 4;
  Widget? get headerDivider => null;
  double get metricsOffset => -10;
  double get noteInset => 0;
  CustomPainter? footer(BuildContext context) => null;

  /// A finish can light the entire dashboard from the motor state, including
  /// the areas behind the system bars. Other routes use the plain backdrop.
  Widget dashboard(BuildContext context, Dashboard d, Widget child) =>
      background(context, child);
  Widget background(BuildContext context, Widget child);
  TextStyle? brandStyle(BuildContext context) => null;
  double get markSize => 30;
  Widget headerIcon(BuildContext context, IconData icon) => Icon(icon);
  String? get controlsFont => null;
  double get latchMargin => 20;
  // Space before the slide instruction for a directional cue.
  double get latchLead => 0;
  TextStyle? get latchStyle => null;
  CustomPainter? padlock(BuildContext context, double open) => null;
  Widget panel(
    BuildContext context,
    Dashboard d,
    ValueNotifier<double> drag,
    double width,
    double height,
  );
  Widget welcome(
    BuildContext context,
    Dashboard d,
    ValueNotifier<double> drag,
    bool feather,
  );
  Widget keyPicture(BuildContext context, Dashboard d);
  CustomPainter logo(BuildContext context, bool front, double progress);
  Widget slab(BuildContext context, Slab slab, GlassPose pose, Widget child);
  CustomPainter rocker(BuildContext context, GlassPose pose, Color? tint);
  Widget choice(BuildContext context, ChoiceFrame frame, Widget child);
  ({double center, Widget track, CustomPainter? halo}) latch(
    BuildContext context,
    LatchFrame frame,
  );
}

typedef ChoiceFrame = ({
  Size size,
  GlassPose pose,
  double inset,
  double cell,
  int count,
  ui.Image label,
});

typedef LatchFrame = ({
  Size size,
  Size handle,
  double inset,
  double travel,
  GlassPose pose,
  bool wide,
  bool searching,
  bool? locked,
  bool? target,
  ui.Image label,
  double fade,
  double slid,
  double flash,
  double phase,
  double press,
  Color light,
  Color hint,
  double glow,
  double trail,
});
