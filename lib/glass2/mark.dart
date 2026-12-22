import 'package:flutter/material.dart';

import '../appearance.dart';
import 'look.dart';

/// The Glass v2 mark: one unbroken line that reads as a scooter and a key.
/// The rear wheel is the bow, the deck is the shaft, the handlebar is the bit.
class KeyLine extends CustomPainter {
  const KeyLine(this.finish, this.progress);
  final Finish finish;
  final double progress;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / 100, size.height / 100);
    final line = Path()
      ..addArc(
        Rect.fromCircle(center: const Offset(23, 71), radius: 16),
        0,
        -6.2831,
      )
      ..moveTo(39, 71)
      ..lineTo(57, 71)
      ..cubicTo(69, 71, 74, 66, 72, 54)
      ..lineTo(65.5, 15)
      ..lineTo(49, 15);
    final drawn = Path();
    final metrics = line.computeMetrics().toList();
    var left = metrics.fold(0.0, (n, m) => n + m.length) * progress;
    for (final m in metrics) {
      drawn.addPath(m.extractPath(0, left.clamp(0, m.length)), Offset.zero);
      left -= m.length;
      if (left <= 0) break;
    }
    final stroke = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 8.5
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..shader = LinearGradient(
        begin: Alignment.bottomLeft,
        end: Alignment.topRight,
        colors: finish.day
            ? const [Color(0xffd92a10), Color(0xfff06a1a), Color(0xffffa53a)]
            : const [Color(0xffff3a1c), Color(0xffff8a3c), Color(0xfffff0d8)],
        stops: const [.08, .48, .88],
      ).createShader(const Rect.fromLTWH(0, 0, 100, 100));
    if (!finish.day) {
      canvas.drawPath(
        drawn,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 12
          ..strokeCap = StrokeCap.round
          ..color = const Color(0x59ff6a2a)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 9),
      );
    }
    canvas.drawPath(drawn, stroke);
    if (progress > .55) {
      canvas.drawCircle(
        const Offset(84, 78),
        9 * Curves.easeOutBack.transform(((progress - .55) / .45).clamp(0, 1)),
        Paint()
          ..color = finish.day
              ? const Color(0xfff06a1a)
              : const Color(0xffffb072),
      );
    }
  }

  @override
  bool shouldRepaint(KeyLine old) =>
      old.finish != finish || old.progress != progress;
}

class KeyBrand extends StatefulWidget {
  const KeyBrand({super.key, required this.replay});
  final int replay;
  @override
  State<KeyBrand> createState() => _KeyBrandState();
}

class _KeyBrandState extends State<KeyBrand>
    with SingleTickerProviderStateMixin {
  late final _draw = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1100),
  )..forward();

  @override
  void didUpdateWidget(KeyBrand old) {
    super.didUpdateWidget(old);
    if (old.replay != widget.replay) _draw.forward(from: 0);
  }

  @override
  void dispose() {
    _draw.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final f = context.finish;
    return FittedBox(
      fit: BoxFit.scaleDown,
      alignment: Alignment.centerLeft,
      child: AnimatedBuilder(
        animation: _draw,
        builder: (context, _) {
          final still = MediaQuery.disableAnimationsOf(context);
          final t = still ? 1.0 : Curves.easeInOutCubic.transform(_draw.value);
          final word = still ? 1.0 : ((_draw.value - .35) / .5).clamp(0.0, 1.0);
          return Row(
            children: [
              CustomPaint(size: const Size.square(30), painter: KeyLine(f, t)),
              const SizedBox(width: 10),
              Opacity(
                opacity: word,
                child: Text(
                  'ScooterKey',
                  style: mona(
                    17,
                    weight: 600,
                    width: 112 + 10 * Curves.easeOut.transform(word) - 10,
                    color: f.text,
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}
