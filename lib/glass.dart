import 'dart:math' as math;

import 'package:flutter/material.dart';

/// Dark, ribbed glass from the Magnetic Theme and Confirm controls.
const glassInk = Color(0xfff8f5f1);

class GlassBed extends CustomPainter {
  const GlassBed({this.ribbed = false});
  final bool ribbed;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final pill = RRect.fromRectAndRadius(
      rect,
      Radius.circular(size.height / 2),
    );
    final paint = Paint();
    canvas.drawRRect(
      pill,
      paint
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xff040406), Color(0xff0b0b0e), Color(0xff111114)],
          stops: [0, .43, 1],
        ).createShader(rect),
    );
    canvas.save();
    canvas.clipRRect(pill);
    paint
      ..shader = null
      ..style = PaintingStyle.stroke
      ..strokeWidth = 5
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4)
      ..color = const Color(0xbe000000);
    canvas.drawRRect(pill.shift(const Offset(0, 2)), paint);
    if (ribbed) {
      paint
        ..maskFilter = null
        ..color = const Color(0x1dffffff)
        ..strokeWidth = .9;
      for (var x = size.width / 2; x < size.width; x += size.height / 10) {
        canvas.drawLine(Offset(x, 0), Offset(x, size.height), paint);
        if (x != size.width / 2) {
          final left = size.width - x;
          canvas.drawLine(Offset(left, 0), Offset(left, size.height), paint);
        }
      }
    }
    canvas.restore();
    canvas.drawRRect(
      pill,
      paint
        ..maskFilter = null
        ..strokeWidth = .8
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Colors.black, Color(0x1cffffff)],
        ).createShader(rect)
        ..color = Colors.white,
    );
  }

  @override
  bool shouldRepaint(GlassBed old) => old.ribbed != ribbed;
}

class GlassLens extends CustomPainter {
  const GlassLens({this.slider = false, this.fill = 0});
  final bool slider;
  final double fill;

  @override
  void paint(Canvas c, Size size) {
    final w = size.width, h = size.height;
    final rect = Offset.zero & size;
    final pill = RRect.fromRectAndRadius(rect, Radius.circular(h / 2));
    final p = Paint()
      ..color = const Color(0xbf000000)
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 5);
    c.drawRRect(pill.shift(const Offset(1, 4)), p);
    p
      ..maskFilter = null
      ..color = Colors.white
      ..shader = const LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [
          Color(0xff494545),
          Color(0xff302e2e),
          Color(0xff151518),
          Color(0xff0c0c0f),
          Color(0xff17171b),
          Color(0xff171719),
        ],
        stops: [0, .075, .3, .51, .88, 1],
      ).createShader(rect);
    c.drawRRect(pill, p);
    c.save();
    c.clipRRect(pill);
    p.shader = const LinearGradient(
      begin: Alignment(-.66, -1.04),
      end: Alignment(-.56, -.32),
      colors: [Color(0x73ffffff), Color(0x1affffff), Color(0x00ffffff)],
      stops: [0, .22, 1],
    ).createShader(rect);
    c.drawRect(rect, p);
    p
      ..shader = null
      ..style = PaintingStyle.stroke;
    for (var side = 0; side < 2; side++) {
      c.save();
      if (side == 1) {
        c.translate(w, 0);
        c.scale(-1, 1);
      }
      p
        ..color = const Color(0x36ffffff)
        ..strokeWidth = 1.2;
      c.drawOval(
        Rect.fromCenter(
          center: Offset(h * .09, h / 2),
          width: h * .107,
          height: h * .31,
        ),
        p,
      );
      final pitch = slider ? w / 10 : h * .114;
      for (var i = 1; i <= (slider ? 4 : 6); i++) {
        final x = h * .09 + i * pitch;
        final bend = slider ? (5 - i) * h * .048 : h * .1;
        p
          ..color = glassInk.withValues(
            alpha: slider ? .14 : .23 * math.pow(1 - i / 7, 1.8),
          )
          ..strokeWidth = slider ? 1.1 : .9;
        c.drawPath(
          Path()
            ..moveTo(x + bend, -1)
            ..cubicTo(x, -1, x, h * .15, x, h / 2)
            ..cubicTo(x, h * .85, x, h + 1, x + bend, h + 1),
          p,
        );
      }
      c.restore();
    }
    if (fill > 0) {
      final x = fill * w;
      final wave = Path()
        ..moveTo(0, 0)
        ..lineTo(x, 0)
        ..cubicTo(x - h * .4, h * .28, x + h * .4, h * .74, x, h)
        ..lineTo(0, h)
        ..close();
      p
        ..style = PaintingStyle.fill
        ..color = Colors.white
        ..shader = const LinearGradient(
          colors: [Color(0xfff68635), Color(0xffffbc80), Color(0xffffe2b7)],
        ).createShader(Rect.fromLTWH(x - w * .6, 0, w * .6, h));
      c.drawPath(wave, p);
      c.drawPath(
        wave,
        p
          ..shader = null
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.2
          ..color = const Color(0xfffff6d8),
      );
    }
    c.restore();
    p
      ..style = PaintingStyle.stroke
      ..color = Colors.white
      ..strokeWidth = 1.25
      ..shader = const LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [
          Color(0x85ffffff),
          Color(0x1fffffff),
          Color(0x06ffffff),
          Color(0x32ffffff),
          Color(0x66fff8ed),
        ],
        stops: [0, .29, .57, .87, 1],
      ).createShader(rect);
    c.drawRRect(pill.deflate(.6), p);
    c.save();
    c.clipRect(Rect.fromLTWH(0, h / 2, w, h / 2));
    c.drawRRect(
      pill.deflate(.6),
      p
        ..strokeWidth = .85
        ..shader = const LinearGradient(
          colors: [
            Color(0x1fffffff),
            Color(0x05ffffff),
            Color(0x23ffffff),
            Color(0x98ffffff),
            Color(0xfffffbe1),
            Color(0x45ffffff),
            Color(0x24ffffff),
          ],
          stops: [0, .17, .34, .55, .76, .94, 1],
        ).createShader(rect),
    );
    c.restore();
  }

  @override
  bool shouldRepaint(GlassLens old) => old.slider != slider || old.fill != fill;
}

class GlassButton extends StatefulWidget {
  const GlassButton({
    super.key,
    required this.onPressed,
    required this.label,
    required this.icon,
    required this.progress,
  });
  final VoidCallback? onPressed;
  final String label;
  final IconData icon;
  final double progress;

  @override
  State<GlassButton> createState() => _GlassButtonState();
}

class _GlassButtonState extends State<GlassButton> {
  bool pressed = false;

  @override
  Widget build(BuildContext context) => Listener(
    onPointerDown: (_) {
      if (widget.onPressed != null) setState(() => pressed = true);
    },
    onPointerUp: (_) => setState(() => pressed = false),
    onPointerCancel: (_) => setState(() => pressed = false),
    child: CustomPaint(
      painter: const GlassBed(),
      child: SizedBox(
        height: 88,
        child: Padding(
          padding: const EdgeInsets.all(8),
          child: AnimatedScale(
            scale: pressed ? .965 : 1,
            duration: const Duration(milliseconds: 105),
            child: TweenAnimationBuilder<double>(
              duration: const Duration(milliseconds: 350),
              curve: Curves.easeOut,
              tween: Tween(end: widget.progress),
              builder: (_, value, child) => CustomPaint(
                painter: GlassLens(fill: value),
                child: value == 0
                    ? child
                    : ShaderMask(
                        blendMode: BlendMode.srcIn,
                        shaderCallback: (bounds) => LinearGradient(
                          colors: const [Color(0xff28180c), glassInk],
                          stops: [value, value],
                        ).createShader(bounds),
                        child: child,
                      ),
              ),
              child: TextButton.icon(
                onPressed: widget.onPressed,
                style:
                    TextButton.styleFrom(
                      foregroundColor: glassInk,
                      disabledForegroundColor: glassInk,
                      textStyle: const TextStyle(
                        fontFamily: 'Roboto',
                        fontSize: 18,
                        fontWeight: FontWeight.w700,
                      ),
                    ).copyWith(
                      overlayColor: const WidgetStatePropertyAll(
                        Colors.transparent,
                      ),
                    ),
                icon: Icon(widget.icon, size: 22),
                label: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(widget.label),
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );
}
