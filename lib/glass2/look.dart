import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../appearance.dart';
import '../controls/skin.dart';

class Glass2 extends ThemeAssets {
  Glass2._(super.images, this.stage, this.slab, this.latch);
  final ui.FragmentProgram stage, slab, latch;

  static Glass2 of(BuildContext context) => context.assets as Glass2;

  static Future<Glass2> load(bool day, ThemeAssets? previous) async {
    final reuse = previous is Glass2 ? previous : null;
    final programs = reuse == null
        ? await Future.wait([
            for (final name in ['stage', 'slab', 'latch'])
              ui.FragmentProgram.fromAsset('shaders/glass2_$name.frag'),
          ])
        : [reuse.stage, reuse.slab, reuse.latch];
    final images = await ThemeAssets.decode('glass2', [
      'light',
      'lamps',
      day ? 'day' : 'glass',
    ], reuse: reuse);
    return Glass2._(images, programs[0], programs[1], programs[2]);
  }

  // All four sampler slots must be bound. Only one of glass and day is
  // used by the selected branch, so alias the other slot to an existing map.
  void bindMaps(ui.FragmentShader shader) {
    final light = images['light']!;
    final maps = [
      light,
      images['glass'] ?? light,
      images['lamps']!,
      images['day'] ?? light,
    ];
    for (final (i, image) in maps.indexed) {
      shader.setImageSampler(i, image, filterQuality: FilterQuality.medium);
    }
  }
}

/// Shader uniforms are mutable. Each mounted glass control owns its own
/// shader, even when the parent control survives a change of finish.
class GlassPaint extends StatefulWidget {
  const GlassPaint(this.program, this.builder, {super.key});
  final ui.FragmentProgram program;
  final Widget Function(ui.FragmentShader shader) builder;

  @override
  State<GlassPaint> createState() => _GlassPaintState();
}

class _GlassPaintState extends State<GlassPaint> {
  late final shader = widget.program.fragmentShader();

  @override
  void dispose() {
    shader.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.builder(shader);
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
