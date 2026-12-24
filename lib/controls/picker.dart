import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../appearance.dart';
import '../glass_motion.dart';
import 'latch.dart';
import 'mark.dart';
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

/// Horizontal strip of selectable preview cards shared by theme and app-icon
/// pickers. Fits side-by-side when space allows and scrolls edge-to-edge on
/// narrower viewports.
class CardStrip<T> extends StatelessWidget {
  const CardStrip({
    super.key,
    required this.inset,
    required this.options,
    required this.value,
    required this.onChanged,
    required this.preview,
    this.aspectRatio = .92,
    this.semanticLabel,
  });

  final EdgeInsets inset;
  final List<(String, T)> options;
  final T value;
  final ValueChanged<T> onChanged;
  final Widget Function(BuildContext, T) preview;
  final double aspectRatio;
  final String Function(String, T)? semanticLabel;

  @override
  Widget build(BuildContext context) {
    final f = context.finish;
    const gap = 10.0;
    // Keep the strip centred when all the cards fit at a slightly smaller
    // size. On phones keep full-size cards and let the strip scroll.
    final available =
        MediaQuery.sizeOf(context).width - 40 - gap * (options.length - 1);
    final fit = available / options.length;
    final cardWidth = fit >= 120 ? math.min(132.0, fit) : 132.0;
    return ThemeStrip(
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
                label: semanticLabel?.call(name, option),
                excludeSemantics: semanticLabel != null,
                onTap: semanticLabel != null ? () => onChanged(option) : null,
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
                            aspectRatio: aspectRatio,
                            child: ExcludeSemantics(
                              child: preview(context, option),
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
    );
  }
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
    final day = value.night != null;
    final options = [
      for (final entry in Finish.cards) (entry.card, entry.variant(day)),
    ];
    // A single-mode finish keeps the original shortcut to Glass v2.
    final base = value.night ?? value;
    final night = base.variant(true) == base ? Finish.night2 : base;
    return Column(
      children: [
        CardStrip<Finish>(
          inset: inset,
          options: options,
          value: value,
          onChanged: onChanged,
          preview: (_, option) => _Thumbnail(option),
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

/// Launcher icon cards showing the rear-wheel default and front-wheel variant.
class AppIconPicker extends StatelessWidget {
  const AppIconPicker({
    super.key,
    required this.inset,
    required this.front,
    required this.onChanged,
  });

  final EdgeInsets inset;
  final bool front;
  final ValueChanged<bool> onChanged;

  static const options = [('Big rear wheel', false), ('Big front wheel', true)];

  @override
  Widget build(BuildContext context) => CardStrip<bool>(
    inset: inset,
    options: options,
    value: front,
    aspectRatio: 1.32,
    semanticLabel: (name, _) => 'App icon: $name',
    onChanged: onChanged,
    preview: (_, isFront) =>
        _AppIconTile(front: isFront, selected: isFront == front),
  );
}

class _AppIconTile extends StatelessWidget {
  const _AppIconTile({required this.front, required this.selected});
  final bool front;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final f = context.finish;
    return ColoredBox(
      color: f.day ? const Color(0x12000000) : const Color(0x36000000),
      child: CustomPaint(
        painter: _AppIconPreviewPainter(
          front: front,
          selected: selected,
          day: f.day,
        ),
      ),
    );
  }
}

class _AppIconPreviewPainter extends CustomPainter {
  const _AppIconPreviewPainter({
    required this.front,
    required this.selected,
    required this.day,
  });

  final bool front, selected, day;

  @override
  void paint(Canvas canvas, Size size) {
    final iconSide = (math.min(size.width, size.height) * .74).clamp(
      44.0,
      96.0,
    );
    final rect = Rect.fromCenter(
      center: size.center(Offset.zero),
      width: iconSide,
      height: iconSide,
    );
    final radius = Radius.circular(iconSide * .225);
    final rrect = RRect.fromRectAndRadius(rect, radius);

    // Soft shadow beneath the launcher badge.
    canvas.drawRRect(
      rrect.shift(const Offset(0, 3)),
      Paint()
        ..color = Color(day ? 0x2e000000 : 0x66000000)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 6),
    );

    canvas.save();
    canvas.clipRRect(rrect);
    canvas.translate(rect.left, rect.top);
    paintAppIcon(canvas, iconSide, front: front);
    canvas.restore();

    canvas.drawRRect(
      rrect,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = selected ? 1.3 : 1.0
        ..color = selected ? const Color(0x52ffb27c) : const Color(0x26ffffff),
    );
  }

  @override
  bool shouldRepaint(_AppIconPreviewPainter old) =>
      old.front != front || old.selected != selected || old.day != day;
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
