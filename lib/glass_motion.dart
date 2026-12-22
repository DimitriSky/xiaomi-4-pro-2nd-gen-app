import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

class _Spring {
  _Spring(this.k, this.damping);
  final double k, damping;
  double value = 0, target = 0, speed = 0;
  bool get moving => value != target || speed != 0;

  void step(double dt, bool reduce) {
    if (!moving) return;
    final count = (dt * 160).ceil().clamp(1, 10);
    final ds = dt / count;
    for (var i = 0; i < count; i++) {
      speed += ((target - value) * k - speed * damping) * ds;
      value += speed * ds;
    }
    if (reduce || ((target - value).abs() < .0002 && speed.abs() < .003)) {
      value = target;
      speed = 0;
    }
  }
}

typedef GlassPose = ({
  Offset lamp,
  double power,
  double press,
  double position,
  double speed,
  double phase,
  double fill,
});

/// Magnetic's three damped springs. The optical pose can lag the user's
/// finger slightly, but it never feeds back into the unlock decision.
class GlassMotion extends StatefulWidget {
  const GlassMotion({
    super.key,
    this.position,
    this.fill = 0,
    this.scanning = false,
    required this.builder,
  });
  final double? position;
  final double fill;
  final bool scanning;
  final Widget Function(GlassPose) builder;

  @override
  State<GlassMotion> createState() => _GlassMotionState();
}

class _GlassMotionState extends State<GlassMotion>
    with SingleTickerProviderStateMixin {
  late final Ticker _ticker = createTicker(_step);
  late final _press = widget.position == null
      ? _Spring(420, 29)
      : _Spring(510, 27);
  final _travel = _Spring(330, 25);
  final _liquid = _Spring(250, 29);
  double _power = 0, _phase = 0;
  Offset _lamp = Offset.zero, _target = Offset.zero;
  Duration _last = Duration.zero;
  bool _lit = false;
  int? _pointer;

  void _wake() {
    if (!_ticker.isActive) {
      _last = Duration.zero;
      _ticker.start();
    }
  }

  @override
  void initState() {
    super.initState();
    _travel.value = _travel.target = widget.position ?? 0;
    _liquid.target = widget.fill;
    if (widget.fill > 0 || widget.scanning) _wake();
  }

  @override
  void didUpdateWidget(GlassMotion oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.position != widget.position ||
        oldWidget.scanning != widget.scanning ||
        oldWidget.fill != widget.fill) {
      _travel.target = widget.position ?? 0;
      if (_pointer != null) {
        _travel.value += (_travel.target - _travel.value) * .46;
        _travel.speed *= .5;
      }
      _liquid.target = widget.fill;
      _wake();
    }
  }

  void _step(Duration elapsed) {
    final reduce = MediaQuery.disableAnimationsOf(context);
    final dt = ((elapsed - _last).inMicroseconds / 1e6).clamp(.001, .05);
    _last = elapsed;
    _press.step(dt, reduce);
    _travel.step(dt, reduce);
    if (_liquid.target == 1) {
      // Reach a genuinely full frame before the success cross-fade.
      _liquid.speed = 0;
      _liquid.value = reduce ? 1 : math.min(1.0, _liquid.value + 5.5 * dt);
    } else {
      _liquid.step(dt, reduce);
    }
    _lamp = Offset.lerp(_lamp, _target, reduce ? 1 : 1 - math.exp(-54 * dt))!;
    if ((_lamp - _target).distance < .2) _lamp = _target;
    final strength = _lit ? 1.0 : 0.0;
    _power += (strength - _power) * (1 - math.exp(-dt * (_lit ? 28 : 17)));
    if (reduce || (strength - _power).abs() < .006) _power = strength;
    final wave =
        (widget.scanning || (widget.fill > 0 && _liquid.value < 1)) && !reduce;
    if (wave) _phase += dt * 6.5;
    if (!wave &&
        !_press.moving &&
        !_travel.moving &&
        !_liquid.moving &&
        _power == strength &&
        _lamp == _target) {
      _ticker.stop();
    }
    setState(() {});
  }

  void _aim(PointerEvent e) {
    if (_pointer != null && _pointer != e.pointer) return;
    _target = e.localPosition;
    if (!_lit) _lamp = _target;
    _lit = true;
    _wake();
  }

  void _release(PointerEvent e) {
    if (_pointer != e.pointer) return;
    _pointer = null;
    _lit = false;
    // A tap can start and finish between two frames.
    if (_press.value < .25) _press.speed = 11;
    _power = math.max(.7, _power);
    _press.target = 0;
    _wake();
  }

  @override
  void dispose() {
    _ticker.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => RepaintBoundary(
    child: MouseRegion(
      onHover: _aim,
      onExit: (_) {
        if (_pointer == null) {
          _lit = false;
          _wake();
        }
      },
      child: Listener(
        behavior: HitTestBehavior.translucent,
        onPointerDown: (event) {
          if (_pointer != null) return;
          _pointer = event.pointer;
          _press.target = 1;
          _aim(event);
        },
        onPointerMove: _aim,
        onPointerUp: _release,
        onPointerCancel: _release,
        child: widget.builder((
          lamp: _lamp,
          power: _power,
          press: _press.value,
          position: _travel.value,
          speed: _travel.speed.abs(),
          phase: _phase,
          fill: _liquid.value.clamp(0, 1),
        )),
      ),
    ),
  );
}
