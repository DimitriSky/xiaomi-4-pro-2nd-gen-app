import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../appearance.dart';
import '../glass_motion.dart';
import 'latch.dart';
import 'slab.dart';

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

/// Small pre-rendered pictures of each theme, with day and night underneath.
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
    final day = value.night != null;
    final options = [
      for (final entry in Finish.cards) (entry.card, entry.variant(day)),
    ];
    // A single-mode finish keeps the original shortcut to Glass v2.
    final base = value.night ?? value;
    final night = base.variant(true) == base ? Finish.night2 : base;
    const gap = 10.0;
    // Keep the strip centred when all the cards fit at a slightly smaller
    // size. On phones keep full-size cards and let the strip scroll.
    final available =
        MediaQuery.sizeOf(context).width - 40 - gap * (options.length - 1);
    final fit = available / options.length;
    final cardWidth = fit >= 120 ? math.min(132.0, fit) : 132.0;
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
                                style: f.lettering(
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
            options: [
              (night, 'Night', Icons.nightlight_round),
              (night.variant(true), 'Day', Icons.wb_sunny_rounded),
            ],
            value: value,
            onChanged: onChanged,
          ),
        ),
      ],
    );
  }
}

class _Thumbnail extends StatelessWidget {
  const _Thumbnail(this.finish);
  final Finish finish;

  @override
  Widget build(BuildContext context) =>
      Image.asset(finish.thumbnail, fit: BoxFit.fill, gaplessPlayback: true);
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
        painter: f.skin!.rocker(context, pose, tint),
      ),
    );
  }
}
