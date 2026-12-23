import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../appearance.dart';
import '../art.dart' show odometerDigits;
import 'look.dart';

/// The picture is composed on this canvas and scaled as one piece.
const stageSize = Size(390, 480);

/// Relights the picture once. Also used for the theme thumbnails.
void paintStage(
  Canvas canvas,
  Size size,
  ui.FragmentShader shader, {
  required bool day,
  double fill = .84,
  double ignite = 1.18,
  double power = 1,
  double pulse = -1,
  double danger = 0,
  double reveal = 1.05,
  double level = 1,
  bool feather = false,
}) {
  shader.floats([
    size.width,
    size.height,
    day ? 1 : 0,
    fill,
    ignite,
    power,
    pulse,
    danger,
    reveal,
    level,
    feather ? 1 : 0,
  ]);
  final maps = Glass2.instance!.maps;
  for (var i = 0; i < 4; i++) {
    shader.setImageSampler(i, maps[i], filterQuality: FilterQuality.medium);
  }
  canvas.drawRect(Offset.zero & size, Paint()..shader = shader);
}

/// The glass scooter. Its filament is the battery gauge: it fills from the
/// tail, along the deck and up the stem. [drag] previews the warm light while
/// the latch moves. Wheels and headlamp wait for a verified unlock.
class Stage extends StatefulWidget {
  const Stage({
    super.key,
    required this.locked,
    required this.battery,
    required this.charging,
    required this.searching,
    required this.drag,
    this.idle = false,
    this.feather = false,
  });
  final bool? locked;
  final int? battery;
  final bool charging, searching, idle, feather;
  final ValueListenable<double> drag;

  @override
  State<Stage> createState() => StageState();
}

class StageState extends State<Stage> with TickerProviderStateMixin {
  static const _full = 1.18;
  late final _reveal = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1400),
  );
  late final _ignite = AnimationController(
    vsync: this,
    upperBound: _full,
    value: widget.locked == false ? _full : 0,
  );
  late final _power = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 620),
    value: widget.locked == false ? 1 : 0,
  );
  late final _pulse = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 2100),
  );
  final _shader = Glass2.instance?.stage.fragmentShader();
  Timer? _beat;

  bool get _still => MediaQuery.disableAnimationsOf(context);
  bool get _known => widget.battery != null || widget.idle;
  double get fill => widget.battery == null ? 1 : widget.battery! / 100;
  double get ignition => _ignite.value;
  double get power => _power.value;
  double get reveal => _reveal.value;

  @override
  void initState() {
    super.initState();
    widget.drag.addListener(_preview);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sync();
  }

  @override
  void didUpdateWidget(Stage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.drag != widget.drag) {
      oldWidget.drag.removeListener(_preview);
      widget.drag.addListener(_preview);
    }
    if (oldWidget.locked != widget.locked) _settle();
    _sync();
  }

  void _sync() {
    if (_known || widget.searching) {
      if (!_reveal.isAnimating && _reveal.value < 1) {
        _still ? _reveal.value = 1 : _reveal.forward();
      }
    } else {
      _reveal.value = 0;
    }
    final beats = (widget.charging || widget.searching) && !_still;
    if (beats && _beat == null) {
      _run();
      // One pulse, then rest. The screen is idle between beats.
      _beat = Timer.periodic(const Duration(milliseconds: 3600), (_) => _run());
    } else if (!beats) {
      _beat?.cancel();
      _beat = null;
    }
  }

  void _run() => _pulse.forward(from: 0);

  void _preview() {
    if (widget.locked != true) return;
    final value = widget.drag.value * _full;
    if (widget.drag.value == 0) {
      _settle();
    } else {
      _ignite.value = value;
    }
  }

  void _settle() {
    final live = widget.locked == false;
    final target = live ? _full : 0.0;
    if (_still) {
      _ignite.value = target;
      _power.value = live ? 1 : 0;
      return;
    }
    if (_ignite.value != target) {
      final distance = (_ignite.value - target).abs() / _full;
      _ignite.animateTo(
        target,
        duration: Duration(milliseconds: 220 + (880 * distance).round()),
        curve: live ? Curves.easeInOutSine : Curves.easeOutCubic,
      );
    }
    live ? _power.forward() : _power.reverse();
  }

  @override
  void dispose() {
    widget.drag.removeListener(_preview);
    _beat?.cancel();
    _reveal.dispose();
    _ignite.dispose();
    _power.dispose();
    _pulse.dispose();
    _shader?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => RepaintBoundary(
    child: CustomPaint(
      size: stageSize,
      painter: _StagePainter(this, context.finish.day),
    ),
  );
}

class _StagePainter extends CustomPainter {
  _StagePainter(this.s, this.day)
    : fill = s.fill,
      battery = s.widget.battery,
      feather = s.widget.feather,
      level = s.widget.idle
          ? .8
          : s.widget.battery == null
          ? .12
          : 1,
      super(
        repaint: Listenable.merge([s._reveal, s._ignite, s._power, s._pulse]),
      );
  final StageState s;
  final bool day, feather;
  final double fill, level;
  final int? battery;

  @override
  void paint(Canvas canvas, Size size) {
    final shader = s._shader;
    if (shader == null) return;
    paintStage(
      canvas,
      size,
      shader,
      day: day,
      fill: fill,
      ignite: s._ignite.value,
      power: s._power.value,
      pulse: s._pulse.isAnimating
          ? -.12 + 1.24 * Curves.easeInOutSine.transform(s._pulse.value)
          : -1,
      danger: battery != null && battery! <= 15 ? 1 : 0,
      reveal: Curves.easeInOutCubic.transform(s._reveal.value) * 1.1 - .05,
      level: level,
      feather: feather,
    );
  }

  @override
  bool shouldRepaint(_StagePainter old) =>
      old.day != day ||
      old.fill != fill ||
      old.level != level ||
      old.feather != feather ||
      old.battery != battery;
}

/// The scooter at rest, for cards. Nothing animates.
class StagePicture extends StatefulWidget {
  const StagePicture({
    super.key,
    required this.day,
    required this.unlocked,
    this.battery,
  });
  final bool day, unlocked;
  final int? battery;
  @override
  State<StagePicture> createState() => _StagePictureState();
}

class _StagePictureState extends State<StagePicture> {
  final _shader = Glass2.instance?.stage.fragmentShader();

  @override
  void dispose() {
    _shader?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => RepaintBoundary(
    child: CustomPaint(
      size: Size.infinite,
      painter: _PicturePainter(widget, _shader),
    ),
  );
}

class _PicturePainter extends CustomPainter {
  const _PicturePainter(this.look, this.shader);
  final StagePicture look;
  final ui.FragmentShader? shader;

  @override
  void paint(Canvas canvas, Size size) {
    if (shader == null) return;
    paintStage(
      canvas,
      size,
      shader!,
      day: look.day,
      fill: (look.battery ?? 100) / 100,
      ignite: look.unlocked ? 1.18 : 0,
      power: look.unlocked ? 1 : 0,
      danger: (look.battery ?? 100) <= 15 ? 1 : 0,
      feather: true,
    );
  }

  @override
  bool shouldRepaint(_PicturePainter old) =>
      old.look.day != look.day ||
      old.look.unlocked != look.unlocked ||
      old.look.battery != look.battery;
}

/// Number wheels under a lens. The clear wheel at the end counts tenths.
class Drums extends StatelessWidget {
  const Drums(this.km, {super.key});
  final double km;
  static const _cell = Size(15, 23);

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
    tween: Tween(begin: 0, end: 1),
    duration: Duration(
      milliseconds: MediaQuery.disableAnimationsOf(context) ? 0 : 1500,
    ),
    curve: Curves.easeOutCubic,
    builder: (context, t, _) => CustomPaint(
      size: Size(odometerDigits(km).length * _cell.width, _cell.height),
      painter: _DrumPainter(odometerDigits(km), t, context.finish),
    ),
  );
}

class _DrumPainter extends CustomPainter {
  const _DrumPainter(this.digits, this.reveal, this.finish);
  final String digits;
  final double reveal;
  final Finish finish;

  @override
  void paint(Canvas canvas, Size size) {
    const cell = Drums._cell;
    final day = finish.day;
    for (var i = 0; i < digits.length; i++) {
      final tenths = i == digits.length - 1;
      final wheel = Rect.fromLTWH(
        i * cell.width,
        0,
        cell.width,
        cell.height,
      ).deflate(.75);
      final shape = RRect.fromRectAndRadius(wheel, const Radius.circular(3.5));
      final glass = tenths
          ? (day ? finish.text : const Color(0xffe6f1f4))
          : (day ? Colors.white : const Color(0xffb9d6df));
      final peak = tenths
          ? .92
          : day
          ? .85
          : .17;
      canvas.drawRRect(
        shape,
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              glass.withValues(alpha: peak * .30),
              glass.withValues(alpha: peak),
              glass.withValues(alpha: peak * .82),
              glass.withValues(alpha: peak * .22),
            ],
            stops: const [0, .36, .62, 1],
          ).createShader(wheel),
      );
      canvas.save();
      canvas.clipRRect(shape);
      // Wheels to the right turn further, as they do on a real counter.
      final travel = (1 - reveal) * (1.4 + i * 1.7);
      final whole = travel.floor();
      final end = int.parse(digits[i]);
      for (var row = 0; row <= 1; row++) {
        final text = TextPainter(
          textDirection: TextDirection.ltr,
          text: TextSpan(
            text: '${(end - whole - row) % 10}',
            style: mona(
              14,
              weight: 600,
              width: 100,
              tabular: true,
              color: tenths
                  ? (day ? Colors.white : const Color(0xff0b1417))
                  : finish.text,
            ),
          ),
        )..layout();
        text.paint(
          canvas,
          Offset(
            wheel.center.dx - text.width / 2,
            wheel.center.dy -
                text.height / 2 +
                (travel - whole - row) * wheel.height,
          ),
        );
        text.dispose();
      }
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(_DrumPainter old) =>
      old.digits != digits || old.reveal != reveal || old.finish != finish;
}

/// Charging bolt, drawn to sit on the text baseline.
class Bolt extends CustomPainter {
  const Bolt(this.color);
  final Color color;
  @override
  void paint(Canvas canvas, Size size) {
    final s = math.min(size.width / 7, size.height / 12);
    canvas.scale(s);
    canvas.drawPath(
      Path()
        ..moveTo(4.6, 0)
        ..lineTo(0, 6.8)
        ..lineTo(3.1, 6.8)
        ..lineTo(2.3, 12)
        ..lineTo(7, 5)
        ..lineTo(3.9, 5)
        ..close(),
      Paint()..color = color,
    );
  }

  @override
  bool shouldRepaint(Bolt old) => old.color != color;
}
