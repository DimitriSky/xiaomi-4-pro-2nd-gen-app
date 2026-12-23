import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'art.dart';
import 'appearance.dart';

// Shagogo's shuffled letter entrances, adapted to the ScooterKey mark.
class ScooterBrand extends StatefulWidget {
  const ScooterBrand({super.key, required this.replay});
  final int replay;
  @override
  State<ScooterBrand> createState() => _ScooterBrandState();
}

class _ScooterBrandState extends State<ScooterBrand>
    with SingleTickerProviderStateMixin {
  final motions = LogoBag();
  late LogoMotion motion = motions.next();
  late final intro = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1350),
  )..forward();

  @override
  void didUpdateWidget(ScooterBrand oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.replay != widget.replay) {
      motion = motions.next();
      intro.forward(from: 0);
    }
  }

  @override
  void dispose() {
    intro.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FittedBox(
    fit: BoxFit.scaleDown,
    alignment: Alignment.centerLeft,
    child: _Mark(intro, motion, context.finish),
  );
}

/// Shared by the original and the Glass v2 wordmark.
enum LogoMotion { stride, ripple, vault, gather, flip }

class LogoBag {
  final _remaining = <LogoMotion>[];
  LogoMotion? _last;

  LogoMotion next() {
    if (_remaining.isEmpty) {
      _remaining.addAll(LogoMotion.values);
      _remaining.shuffle();
      if (_remaining.last == _last) {
        _remaining.insert(0, _remaining.removeLast());
      }
    }
    return _last = _remaining.removeLast();
  }
}

class _Mark extends StatelessWidget {
  const _Mark(this.intro, this.motion, this.finish);
  final Finish finish;
  final LogoMotion motion;

  static const name = 'ScooterKey';
  TextStyle get style => TextStyle(
    fontSize: 22,
    fontWeight: FontWeight.w800,
    letterSpacing: -.95,
    color: finish.text,
  );
  final Animation<double> intro;

  @override
  Widget build(BuildContext context) {
    final animation = intro;
    final word = Text(name, style: style);
    if (MediaQuery.disableAnimationsOf(context)) {
      return logo(word, 1);
    }
    return AnimatedBuilder(
      animation: animation,
      child: word,
      builder: (_, child) => logo(child!, animation.value),
    );
  }

  Widget logo(Widget word, double progress) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Transform(
        alignment: Alignment.center,
        transform: emblem(progress),
        child: const CustomPaint(painter: Emblem(), size: Size.square(36)),
      ),
      const SizedBox(width: 9),
      Transform(
        transform: Matrix4.skewX(-.12),
        alignment: Alignment.center,
        child: LogoLetters(
          name,
          progress: progress,
          motion: motion,
          style: style,
          accent: finish.accent,
          child: word,
        ),
      ),
    ],
  );

  Matrix4 emblem(double progress) {
    final t = (progress / .52).clamp(0.0, 1.0);
    final arc = math.sin(t * math.pi);
    return switch (motion) {
      LogoMotion.stride => Matrix4.identity(),
      LogoMotion.ripple => Matrix4.translationValues(0, -8 * arc, 0),
      LogoMotion.vault => Matrix4.rotationZ(-.5 * arc),
      LogoMotion.gather =>
        Matrix4.identity()..scaleByDouble(1 + .25 * arc, 1 - .18 * arc, 1, 1),
      LogoMotion.flip => Matrix4.rotationY((1 - t) * math.pi / 2),
    };
  }
}

/// Letters that jump, fold or gather into place. The final word reserves its
/// own bounds, so nothing around it moves.
class LogoLetters extends StatelessWidget {
  const LogoLetters(
    this.name, {
    super.key,
    required this.progress,
    required this.motion,
    required this.style,
    required this.accent,
    required this.child,
  });
  final String name;
  final double progress;
  final LogoMotion motion;
  final TextStyle style;
  final Color accent;

  /// The finished word in the same style.
  final Widget child;

  @override
  Widget build(BuildContext context) => progress == 1
      ? child
      : Stack(
          clipBehavior: Clip.none,
          children: [
            // Reserve the final, kerned wordmark's exact bounds and accessible label.
            Opacity(opacity: 0, alwaysIncludeSemantics: true, child: child),
            Positioned.fill(
              child: ExcludeSemantics(
                child: FittedBox(
                  fit: BoxFit.fill,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      for (var i = 0; i < name.length; i++) letter(i, progress),
                    ],
                  ),
                ),
              ),
            ),
          ],
        );

  Widget letter(int index, double progress) {
    // Scale the original seven-letter stagger to ScooterKey's ten letters.
    final slot = index * 6 / (name.length - 1);
    final lastPair = index >= name.length - 2;
    final side = index.isEven ? 1.0 : -1.0;
    final start = switch (motion) {
      LogoMotion.stride => .14 + slot * .064 + (lastPair ? .076 : 0),
      LogoMotion.ripple => .08 + slot * .074,
      LogoMotion.vault => .08 + (6 - slot) * .07,
      LogoMotion.gather => .10 + (slot - 3).abs() * .13,
      LogoMotion.flip => .12 + slot * .075,
    };
    final t = ((progress - start) / .40).clamp(0.0, 1.0);
    final travel = 1 - Curves.easeOutCubic.transform(t);
    final arc = math.sin(t * math.pi);
    final landing = Curves.easeOutBack.transform(t);
    final (offset, angle, scale) = switch (motion) {
      LogoMotion.stride => (
        Offset(
          (lastPair ? 54 : 36) * travel,
          travel * 13 - (lastPair ? 24 : 15) * arc * (1 - t),
        ),
        (lastPair ? .55 : .24) * travel,
        .64 + .36 * landing,
      ),
      LogoMotion.ripple => (
        Offset(0, 22 * travel - 10 * arc),
        -.18 * arc,
        .7 + .3 * landing,
      ),
      LogoMotion.vault => (
        Offset(-26 * travel, -28 * travel + 6 * arc),
        -.7 * travel,
        1.0,
      ),
      LogoMotion.gather => (
        Offset((3 - slot) * 14 * travel, side * 12 * travel),
        side * .36 * travel,
        landing,
      ),
      LogoMotion.flip => (Offset(0, side * 8 * travel), 0.0, 1.0),
    };
    return Transform.translate(
      offset: offset,
      child: Transform(
        alignment: Alignment.center,
        transform: motion == LogoMotion.flip
            ? Matrix4.rotationY(side * (1 - landing) * math.pi / 2)
            : Matrix4.rotationZ(angle),
        child: Transform.scale(
          scale: scale,
          alignment: Alignment.bottomCenter,
          child: Opacity(
            opacity: (t * 4).clamp(0, 1),
            child: Text(
              name[index],
              style: style.copyWith(
                color: Color.lerp(
                  accent,
                  style.color,
                  Curves.easeInOut.transform(t),
                )!,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
