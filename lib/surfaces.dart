import 'package:flutter/material.dart';

import 'appearance.dart';
import 'feedback.dart';
import 'glass.dart';
import 'glass_motion.dart';
import 'glass2/slab.dart';
import 'instrument/parts.dart';

/// Each route owns its backdrop, including during a platform push or swipe back.
class AppScaffold extends StatelessWidget {
  const AppScaffold({super.key, required this.body, this.title});
  final Widget body;
  final String? title;

  @override
  Widget build(BuildContext context) {
    final finish = context.finish;
    final scaffold = Scaffold(
      appBar: title == null
          ? null
          : AppBar(
              leading: BackButton(
                onPressed: Tactile.button(() => Navigator.maybePop(context)),
              ),
              title: Text(title!),
              backgroundColor: finish.glass ? Colors.transparent : finish.base,
            ),
      body: body,
    );
    if (!finish.glass) return scaffold;
    if (finish.steel) {
      return CustomPaint(painter: const SteelPlate(), child: scaffold);
    }
    if (finish.v2) {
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
        child: scaffold,
      );
    }
    return CustomPaint(painter: _Backdrop(finish.day), child: scaffold);
  }
}

class _Backdrop extends CustomPainter {
  const _Backdrop(this.day);
  final bool day;
  @override
  void paint(Canvas canvas, Size size) {
    final bounds = Offset.zero & size;
    canvas.drawRect(
      bounds,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: day
              ? const [Color(0xffeeeae3), Color(0xffe5e0d7), Color(0xffded8ce)]
              : const [Color(0xff111011), Color(0xff0c0c0f), Color(0xff0e0e10)],
          stops: const [0, .6, 1],
        ).createShader(bounds),
    );
    void pool(double x, double y, double radius, Color color) {
      canvas.drawRect(
        bounds,
        Paint()
          ..shader = RadialGradient(
            center: Alignment(2 * x - 1, 2 * y - 1),
            radius: radius,
            colors: [color, color.withValues(alpha: 0)],
          ).createShader(bounds),
      );
    }

    if (day) {
      pool(.05, -.15, 1.5, const Color(0xb0fff5d8));
      pool(.31, 0, 1.1, const Color(0x8afffaf0));
      pool(.09, .99, 1.3, const Color(0x80fff9eb));
    } else {
      pool(.23, 0, 1.3, const Color(0x12ffffff));
      pool(.06, 1, 1.35, const Color(0x45412e33));
    }
  }

  @override
  bool shouldRepaint(_Backdrop old) => old.day != day;
}

class SurfacePanel extends StatelessWidget {
  const SurfacePanel({
    super.key,
    required this.child,
    this.padding = EdgeInsets.zero,
    this.radius = 26,
    this.selected = false,
  });
  final Widget child;
  final EdgeInsets padding;
  final double radius;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final finish = context.finish;
    if (finish.v2) {
      return Slab(
        radius: radius,
        padding: padding,
        selected: selected,
        child: child,
      );
    }
    final content = Padding(padding: padding, child: child);
    if (!finish.glass) {
      return DecoratedBox(
        decoration: BoxDecoration(
          color: finish.surface,
          borderRadius: BorderRadius.circular(radius),
          border: selected
              ? Border.all(color: finish.accent, width: 1.6)
              : null,
        ),
        child: content,
      );
    }
    return GlassMotion(
      builder: (pose) => CustomPaint(
        painter: _Frost(finish, pose, radius, selected),
        child: content,
      ),
    );
  }
}

/// The broad highlight follows contact. Two reflections trace the polished lip.
class _Frost extends CustomPainter {
  const _Frost(this.finish, this.pose, this.radius, this.selected);
  final Finish finish;
  final GlassPose pose;
  final double radius;
  final bool selected;
  @override
  void paint(Canvas c, Size size) {
    final day = finish.day;
    final rect = Offset.zero & size;
    final rim = RRect.fromRectAndRadius(rect, Radius.circular(radius));
    final p = Paint()
      ..color = day ? const Color(0x1b654e33) : const Color(0x45000000)
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 9);
    c.save();
    c.clipPath(
      Path()
        ..fillType = PathFillType.evenOdd
        ..addRect(rect.inflate(36))
        ..addRRect(rim),
    );
    c.drawRRect(rim.shift(const Offset(0, 6)), p);
    c.restore();
    p
      ..maskFilter = null
      ..color = Colors.white
      ..shader = LinearGradient(
        begin: const Alignment(-.12, -1),
        end: Alignment.bottomCenter,
        colors: day
            ? const [Color(0xbcfffefa), Color(0x76fffffb)]
            : const [Color(0x1afffafa), Color(0x0cfffffb)],
      ).createShader(rect);
    c.drawRRect(rim, p);
    if (pose.power > 0) {
      p.shader = RadialGradient(
        center: Alignment(
          2 * pose.lamp.dx / size.width - 1,
          2 * pose.lamp.dy / size.height - 1,
        ),
        radius: 150 / size.shortestSide,
        colors: [
          Colors.white.withValues(alpha: pose.power * (day ? .52 : .09)),
          const Color(0x00ffffff),
        ],
      ).createShader(rect);
      c.drawRRect(rim, p);
    }
    p
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.1
      ..shader = LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        stops: const [0, .22, .5, .78, 1],
        colors: day
            ? const [
                Colors.white,
                Color(0xccffffff),
                Color(0x55ffffff),
                Color(0x64ffffff),
                Colors.white,
              ]
            : const [
                Color(0x95ffffff),
                Color(0x30fffcf6),
                Color(0x0cffffff),
                Color(0x1affffff),
                Color(0x69fffcf6),
              ],
      ).createShader(rect);
    c.drawRRect(rim.deflate(.55), p);
    if (selected) {
      c.drawRRect(
        rim.deflate(.8),
        p
          ..shader = null
          ..color = finish.accent
          ..strokeWidth = 1.6,
      );
    }
  }

  @override
  bool shouldRepaint(_Frost old) =>
      old.finish != finish ||
      old.pose != pose ||
      old.radius != radius ||
      old.selected != selected;
}

class SurfaceIcon extends StatelessWidget {
  const SurfaceIcon({
    super.key,
    required this.tooltip,
    required this.icon,
    required this.onPressed,
    this.tonal = false,
  });
  final String tooltip;
  final Widget icon;
  final VoidCallback? onPressed;
  final bool tonal;
  @override
  Widget build(BuildContext context) {
    final f = context.finish;
    if (f.v2) {
      return SlabIcon(tooltip: tooltip, icon: icon, onPressed: onPressed);
    }
    final button = IconButton(
      onPressed: onPressed,
      tooltip: tooltip,
      icon: icon,
      style: IconButton.styleFrom(
        foregroundColor: f.text,
        backgroundColor: tonal && !f.glass ? f.surface : null,
      ),
    );
    if (!f.glass) return button;
    return GlassMotion(
      builder: (pose) => Transform.scale(
        scale: 1 - .07 * pose.press,
        child: CustomPaint(
          painter: GlassLens(pose: pose, day: f.day, fluted: false),
          child: button,
        ),
      ),
    );
  }
}

class SurfaceAction extends StatelessWidget {
  const SurfaceAction({
    super.key,
    required this.label,
    required this.icon,
    required this.onPressed,
  });
  final String label;
  final IconData icon;
  final VoidCallback? onPressed;
  @override
  Widget build(BuildContext context) => context.finish.v2
      ? SlabAction(label: label, icon: icon, onPressed: onPressed)
      : context.finish.glass
      ? GlassButton(
          onPressed: onPressed,
          label: label,
          icon: icon,
          progress: 0,
          compact: true,
        )
      : FilledButton.icon(
          onPressed: onPressed,
          icon: Icon(icon),
          label: Text(label),
        );
}
