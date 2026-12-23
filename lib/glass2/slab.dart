import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../appearance.dart';
import '../glass_motion.dart';
import '../instrument/parts.dart';
import 'look.dart';

/// A cast slab lit from outside. [lamp] is the light's position relative to
/// the slab, in fractions of its width and in logical pixels vertically.
class Slab extends StatefulWidget {
  const Slab({
    super.key,
    required this.child,
    this.radius = 28,
    this.padding = EdgeInsets.zero,
    this.tint,
    this.energy = .55,
    this.lamp = const Offset(.3, -150),
    this.raised = false,
    this.frosted = false,
    this.selected = false,
  });
  final Widget child;
  final double radius, energy;
  final EdgeInsets padding;
  final Color? tint;
  final Offset lamp;
  final bool raised, frosted, selected;

  @override
  State<Slab> createState() => _SlabState();
}

class _SlabState extends State<Slab> {
  final _shader = Glass2.instance?.slab.fragmentShader();

  @override
  void dispose() {
    _shader?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final finish = context.finish;
    final content = Padding(padding: widget.padding, child: widget.child);
    final body = GlassMotion(
      builder: (pose) => Transform.scale(
        scale: widget.raised ? 1 - .035 * pose.press : 1,
        child: CustomPaint(
          painter: _SlabPainter(
            _shader,
            finish,
            pose,
            widget.radius,
            widget.tint ?? Glow.of(true, finish.day),
            widget.energy,
            widget.lamp,
            widget.raised,
            widget.selected,
          ),
          child: content,
        ),
      ),
    );
    if (!widget.frosted || finish.steel) return body;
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
  final ui.FragmentShader? shader;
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
    if (finish.steel) {
      paintSteelSlab(
        canvas,
        size,
        radius: radius,
        raised: raised,
        pose: pose,
        alarm: tint == Glow.alarm,
      );
    } else if (finish.day || raised) {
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
    if (finish.steel) {
      // Already drawn in metal.
    } else if (shader == null) {
      canvas.drawRRect(shape, paint..color = finish.surface);
    } else {
      shader!.floats([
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
    }
    if (selected) {
      canvas.drawRRect(
        finish.steel
            ? RRect.fromRectAndRadius(
                rect.deflate(.9),
                Radius.circular(math.min(radius, 18)),
              )
            : shape.deflate(.9),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.8
          ..color = finish.steel ? signal : finish.accent,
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

/// A round button cut from the same glass.
class SlabIcon extends StatelessWidget {
  const SlabIcon({
    super.key,
    required this.icon,
    required this.tooltip,
    required this.onPressed,
    this.tint,
  });
  final Widget icon;
  final String tooltip;
  final VoidCallback? onPressed;
  final Color? tint;

  @override
  Widget build(BuildContext context) => Slab(
    radius: 24,
    raised: true,
    tint: tint,
    lamp: const Offset(.5, 150),
    child: IconButton(
      onPressed: onPressed,
      tooltip: tooltip,
      icon: icon,
      iconSize: 21,
      style: IconButton.styleFrom(
        foregroundColor: context.finish.text,
        disabledForegroundColor: context.finish.secondary,
        fixedSize: const Size.square(48),
      ),
    ),
  );
}

class SlabAction extends StatelessWidget {
  const SlabAction({
    super.key,
    required this.label,
    required this.icon,
    required this.onPressed,
  });
  final String label;
  final IconData icon;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final f = context.finish;
    return Slab(
      radius: 32,
      raised: true,
      tint: Glow.of(false, f.day),
      energy: onPressed == null ? .2 : 2.6,
      lamp: const Offset(.5, 88),
      child: SizedBox(
        width: double.infinity,
        height: 64,
        child: TextButton.icon(
          onPressed: onPressed,
          icon: Icon(icon, size: 21),
          label: FittedBox(fit: BoxFit.scaleDown, child: Text(label)),
          style: TextButton.styleFrom(
            foregroundColor: f.text,
            disabledForegroundColor: f.secondary,
            overlayColor: Colors.transparent,
            textStyle: mona(17, weight: 600),
          ),
        ),
      ),
    );
  }
}
