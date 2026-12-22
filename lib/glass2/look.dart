import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Shared materials for Glass v2: one typeface, two temperatures of light.
///
/// Locked is moonlight. Unlocked is the scooter's own light, from tail red
/// to headlamp white. Nothing else on the page has a color of its own.
abstract final class Glow {
  static const moon = Color(0xff7fc0d6), ember = Color(0xffff8a45);
  static const deepMoon = Color(0xff2b7a94), deepEmber = Color(0xfff0601c);
  static const alarm = Color(0xffff4a3a);

  static Color of(bool? locked, bool day) =>
      locked == false ? (day ? deepEmber : ember) : (day ? deepMoon : moon);
}

TextStyle mona(
  double size, {
  double weight = 500,
  double width = 108,
  double spacing = 0,
  double? height,
  Color? color,
  bool tabular = false,
}) => TextStyle(
  fontFamily: 'Mona Sans',
  fontSize: size,
  height: height,
  letterSpacing: spacing,
  color: color,
  fontWeight: FontWeight.values[(weight / 100).round().clamp(1, 9) - 1],
  fontVariations: [FontVariation('wght', weight), FontVariation('wdth', width)],
  fontFeatures: tabular ? const [FontFeature.tabularFigures()] : null,
);

/// GPU programs and light maps, loaded once before the first frame.
class Glass2 {
  Glass2._(this.stage, this.slab, this.latch, this.maps, this.blank);
  final ui.FragmentProgram stage, slab, latch;
  final List<ui.Image> maps;
  final ui.Image blank;
  static Glass2? instance;

  static Future<void> load() async {
    if (instance != null) return;
    Future<ui.Image> map(String name) async {
      final data = await rootBundle.load('assets/glass2/$name.webp');
      final codec = await ui.instantiateImageCodec(data.buffer.asUint8List());
      final frame = await codec.getNextFrame();
      codec.dispose();
      return frame.image;
    }

    final (programs, maps) = await (
      Future.wait([
        for (final name in ['stage', 'slab', 'latch'])
          ui.FragmentProgram.fromAsset('shaders/glass2_$name.frag'),
      ]),
      Future.wait([
        for (final name in ['light', 'glass', 'lamps', 'day']) map(name),
      ]),
    ).wait;
    final recorder = ui.PictureRecorder();
    Canvas(recorder);
    final picture = recorder.endRecording();
    final blank = picture.toImageSync(4, 4);
    picture.dispose();
    instance = Glass2._(programs[0], programs[1], programs[2], maps, blank);
  }
}

extension Uniforms on ui.FragmentShader {
  void floats(Iterable<double> values) {
    var i = 0;
    for (final v in values) {
      setFloat(i++, v);
    }
  }
}

List<double> rgb(Color c) => [c.r, c.g, c.b];
