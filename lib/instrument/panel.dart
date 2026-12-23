import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';

import '../art.dart' show odometerDigits;
import '../controls/look.dart';
import '../scooter.dart';
import 'parts.dart';

/// The faceplate of the Instrument theme: status and pilot lamp, the engraved
/// scooter, and three readings on real dials.
class InstrumentPanel extends StatelessWidget {
  const InstrumentPanel(this.d, {super.key, required this.drag});
  final Dashboard d;
  final ValueNotifier<double> drag;

  static const width = 390.0;
  static const _dials = 160.0;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final height = (width * box.maxHeight / box.maxWidth).clamp(486.0, 640.0);
      final top = height - _dials - 8;
      // The scooter takes all the room above the dials.
      const drawing = SteelScooter.size;
      final scooter = math.min(drawing.height, top - 34) * drawing.aspectRatio;
      final left = (width - scooter) / 2 + (drawing.width - scooter) * .22;
      final above = top - scooter / drawing.aspectRatio - 5;
      // On a short panel the title ends before the handlebar.
      final clear = above > 66;
      return FittedBox(
        child: SizedBox(
          width: width,
          height: height,
          child: MediaQuery.withClampedTextScaling(
            maxScaleFactor: 1.12,
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                Positioned(
                  left: left,
                  top: above,
                  width: scooter,
                  height: scooter / drawing.aspectRatio,
                  child: RepaintBoundary(
                    child: CustomPaint(
                      painter: SteelScooter(Machined.of(context)),
                    ),
                  ),
                ),
                Positioned(
                  left: 22,
                  top: 16,
                  width: clear ? 232 : left + scooter * .573 - 37,
                  child: _Status(d),
                ),
                Positioned(
                  left: 346 - 60,
                  top: 42 - 60,
                  width: 120,
                  height: 120,
                  child: IgnorePointer(
                    child: PilotLamp(
                      lit: d.data?.locked == false,
                      waiting: d.busy,
                      drag: drag,
                    ),
                  ),
                ),
                Positioned(
                  left: 20,
                  top: top,
                  width: 218,
                  height: _dials,
                  child: RangeDial(
                    km: d.range,
                    battery: d.data?.battery,
                    kick: d.data?.locked,
                  ),
                ),
                Positioned(
                  left: 256,
                  top: top,
                  width: 112,
                  height: 112,
                  child: BatteryDial(
                    percent: d.data?.battery,
                    charging: d.stats.charging == true,
                    kick: d.data?.locked,
                  ),
                ),
                Positioned(
                  left: 254,
                  top: top + _dials - 40,
                  width: 116,
                  height: 40,
                  child: Counter(d.data?.total),
                ),
              ],
            ),
          ),
        ),
      );
    },
  );
}

class _Status extends StatelessWidget {
  const _Status(this.d);
  final Dashboard d;

  @override
  Widget build(BuildContext context) {
    final locked = d.data?.locked;
    final time = d.updated == null
        ? ''
        : TimeOfDay.fromDateTime(d.updated!).format(context);
    return Semantics(
      liveRegion: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          TweenAnimationBuilder<double>(
            key: ValueKey(locked),
            tween: Tween(begin: 0, end: 1),
            duration: Duration(
              milliseconds: MediaQuery.disableAnimationsOf(context) ? 0 : 260,
            ),
            builder: (_, t, _) => Opacity(
              opacity: t,
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Text(
                  locked == null
                      ? (d.busy ? 'Connecting' : 'Unknown')
                      : locked
                      ? 'Locked'
                      : 'Unlocked',
                  maxLines: 1,
                  style: printed(40, weight: 720, spacing: -1.2, height: 1.1),
                ),
              ),
            ),
          ),
          const SizedBox(height: 2),
          Text(
            d.progress ??
                (d.demo
                    ? 'Simulated motor'
                    : locked == null
                    ? 'Tap Reconnect'
                    : 'Checked $time'),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: printed(14.5, weight: 540),
          ),
        ],
      ),
    );
  }
}

/// A filament lamp behind an orange jewel. It warms up under the finger,
/// burns while the motor is unlocked and blinks while the scooter answers.
class PilotLamp extends StatefulWidget {
  const PilotLamp({
    super.key,
    required this.lit,
    required this.waiting,
    required this.drag,
  });
  final bool lit, waiting;
  final ValueNotifier<double> drag;

  @override
  State<PilotLamp> createState() => _PilotLampState();
}

class _PilotLampState extends State<PilotLamp> with TickerProviderStateMixin {
  late final _heat = AnimationController(
    vsync: this,
    value: widget.lit ? 1 : 0,
    duration: const Duration(milliseconds: 420),
    reverseDuration: const Duration(milliseconds: 620),
  );
  late final _blink = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 520),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _wait();
  }

  @override
  void didUpdateWidget(PilotLamp old) {
    super.didUpdateWidget(old);
    if (old.lit != widget.lit) {
      MediaQuery.disableAnimationsOf(context)
          ? _heat.value = widget.lit ? 1 : 0
          : widget.lit
          ? _heat.forward()
          : _heat.reverse();
    }
    if (old.waiting != widget.waiting) _wait();
  }

  void _wait() {
    if (widget.waiting && !MediaQuery.disableAnimationsOf(context)) {
      if (!_blink.isAnimating) _blink.repeat(reverse: true);
    } else {
      _blink
        ..stop()
        ..value = 0;
    }
  }

  @override
  void dispose() {
    _heat.dispose();
    _blink.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => RepaintBoundary(
    child: CustomPaint(
      painter: _LampPainter(Machined.of(context), _heat, _blink, widget.drag),
    ),
  );
}

class _LampPainter extends CustomPainter {
  final Machined parts;
  _LampPainter(this.parts, this.heat, this.blink, this.drag)
    : super(repaint: Listenable.merge([heat, blink, drag]));
  final Animation<double> heat, blink;
  final ValueNotifier<double> drag;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    parts.draw(canvas, 'lamp', rect);
    final warm = Curves.easeIn.transform(drag.value.clamp(0.0, 1.0)) * .75;
    final level = math.max(
      math.max(heat.value, warm),
      Curves.easeInOut.transform(blink.value) * .85,
    );
    if (level <= 0) return;
    parts.draw(
      canvas,
      'lamplight',
      rect,
      paint: Paint()
        ..filterQuality = FilterQuality.medium
        ..color = Color.fromRGBO(0, 0, 0, level.clamp(0, 1)),
    );
  }

  @override
  bool shouldRepaint(_LampPainter old) => false;
}

/// A needle with weight. It swings to its reading, overshoots a little, and
/// shivers when [kick] changes, as the bolt hits.
class Needle extends StatefulWidget {
  const Needle({
    super.key,
    required this.value,
    required this.kick,
    required this.painter,
  });
  final double value;
  final Object? kick;
  final CustomPainter Function(Animation<double> at) painter;

  @override
  State<Needle> createState() => _NeedleState();
}

class _NeedleState extends State<Needle> with SingleTickerProviderStateMixin {
  late final _at = AnimationController.unbounded(vsync: this);
  static final _spring = SpringDescription.withDampingRatio(
    mass: 1,
    stiffness: 70,
    ratio: .46,
  );

  void _go(double push) {
    if (MediaQuery.disableAnimationsOf(context)) {
      _at.value = widget.value;
      return;
    }
    _at.animateWith(
      SpringSimulation(
        _spring,
        _at.value,
        widget.value,
        _at.velocity + push,
        tolerance: const Tolerance(distance: .0008, velocity: .004),
      ),
    );
  }

  bool _started = false;
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    _go(0);
  }

  @override
  void didUpdateWidget(Needle old) {
    super.didUpdateWidget(old);
    final hit = old.kick != null && old.kick != widget.kick;
    if (old.value != widget.value || hit) _go(hit ? .55 : 0);
  }

  @override
  void dispose() {
    _at.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      RepaintBoundary(child: CustomPaint(painter: widget.painter(_at)));
}

void _pointer(
  Canvas canvas,
  Offset pivot,
  double from,
  double to,
  double angle,
  double weight,
) {
  Path shape(Offset shift) {
    final way = Offset(math.sin(angle), -math.cos(angle));
    final side = Offset(-way.dy, way.dx);
    final a = pivot + way * from + shift, b = pivot + way * to + shift;
    return Path()
      ..moveTo(a.dx - side.dx * weight, a.dy - side.dy * weight)
      ..lineTo(b.dx - side.dx * .45, b.dy - side.dy * .45)
      ..lineTo(b.dx + side.dx * .45, b.dy + side.dy * .45)
      ..lineTo(a.dx + side.dx * weight, a.dy + side.dy * weight)
      ..close();
  }

  canvas.drawPath(
    shape(const Offset(1.6, 2.8)),
    Paint()
      ..color = const Color(0x52302a1c)
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 1.3),
  );
  canvas.drawPath(shape(Offset.zero), Paint()..color = steelInk);
}

/// The lower half of a dial is covered by a printed card. The needle comes
/// out from behind it, so it never crosses the number.
void _card(Canvas canvas, Path face, Offset pivot, double radius) {
  final card = Path.combine(
    PathOperation.intersect,
    face,
    Path()..addOval(Rect.fromCircle(center: pivot, radius: radius)),
  );
  canvas.save();
  canvas.clipPath(face);
  canvas.drawPath(
    card.shift(const Offset(.8, 1.2)),
    Paint()
      ..color = const Color(0x59382f1d)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 2.2),
  );
  final box = card.getBounds();
  canvas.drawPath(
    card,
    Paint()
      ..shader = const LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [Color(0xfff1ebda), Color(0xffe6dfcb)],
      ).createShader(box),
  );
  canvas.drawPath(
    card,
    Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = .8
      ..color = const Color(0x99ffffff),
  );
  canvas.restore();
}

/// Daylight on the cover glass.
void _glare(Canvas canvas, Path face, Rect box) {
  canvas.save();
  canvas.clipPath(face);
  canvas.drawPath(
    Path()
      ..moveTo(box.left, box.top)
      ..lineTo(box.left + box.width * .62, box.top)
      ..lineTo(box.left + box.width * .22, box.bottom)
      ..lineTo(box.left, box.bottom)
      ..close(),
    Paint()
      ..shader = const LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [Color(0x47ffffff), Color(0x0affffff)],
      ).createShader(box),
  );
  canvas.restore();
}

void _text(
  Canvas canvas,
  String text,
  Offset centre,
  TextStyle style, {
  TextScaler scaler = TextScaler.noScaling,
}) {
  final t = TextPainter(
    textDirection: TextDirection.ltr,
    textScaler: scaler,
    text: TextSpan(text: text, style: style),
  )..layout();
  t.paint(canvas, centre - Offset(t.width / 2, t.height / 2));
  t.dispose();
}

/// The end of the range scale: a round number just above a full charge.
double fullScale(double? km, int? battery) {
  if (km == null) return 30;
  final full = battery == null || battery < 5 ? km : km * 100 / battery;
  for (final end in [15.0, 30.0, 45.0, 60.0, 90.0, 120.0]) {
    if (full <= end && km <= end) return end;
  }
  return (km / 60).ceil() * 60.0;
}

class RangeDial extends StatelessWidget {
  const RangeDial({super.key, this.km, this.battery, this.kick});
  final double? km;
  final int? battery;
  final Object? kick;

  @override
  Widget build(BuildContext context) {
    final end = fullScale(km, battery);
    final scaler = MediaQuery.textScalerOf(context);
    return Stack(
      fit: StackFit.expand,
      children: [
        RepaintBoundary(
          child: CustomPaint(painter: _RangeFace(Machined.of(context), end)),
        ),
        Needle(
          value: (km ?? 0) / end,
          kick: kick,
          painter: (at) => _RangeNeedle(at),
        ),
        CustomPaint(painter: _RangeCard(km, scaler)),
      ],
    );
  }
}

abstract final class _Range {
  static const pivot = Offset(109, 172), sweep = .70;
  static double angle(double v) => sweep * (2 * v - 1);
  static Path get face => Path()
    ..moveTo(6.6, 32)
    ..quadraticBezierTo(6.8, 23.5, 15, 21.6)
    ..quadraticBezierTo(109, -8.6, 203, 21.6)
    ..quadraticBezierTo(211.2, 23.5, 211.4, 32)
    ..lineTo(211.4, 142)
    ..quadraticBezierTo(211, 153, 200, 153.4)
    ..lineTo(18, 153.4)
    ..quadraticBezierTo(7, 153, 6.6, 142)
    ..close();
}

class _RangeFace extends CustomPainter {
  final Machined parts;
  const _RangeFace(this.parts, this.end);
  final double end;

  @override
  void paint(Canvas canvas, Size size) {
    parts.draw(canvas, 'range', Offset.zero & size);
    final steps = 30, major = 10;
    for (var i = 0; i <= steps; i++) {
      final a = _Range.angle(i / steps);
      final way = Offset(math.sin(a), -math.cos(a));
      final long = i % major == 0, mid = i % 5 == 0;
      canvas.drawLine(
        _Range.pivot + way * 131,
        _Range.pivot +
            way *
                (long
                    ? 118
                    : mid
                    ? 121.5
                    : 125),
        Paint()
          ..color = steelInk
          ..strokeWidth = long ? 1.9 : (mid ? 1.3 : .9),
      );
      if (long) {
        _text(
          canvas,
          '${(end * i / steps).round()}',
          _Range.pivot + way * 142,
          mona(12, weight: 620, width: 96, color: steelInk),
        );
      }
    }
  }

  @override
  bool shouldRepaint(_RangeFace old) => old.end != end;
}

class _RangeNeedle extends CustomPainter {
  _RangeNeedle(this.at) : super(repaint: at);
  final Animation<double> at;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.clipPath(_Range.face);
    // The stops at both ends of the scale are real.
    final a = _Range.angle(at.value.clamp(-.03, 1.03));
    _pointer(canvas, _Range.pivot, 60, 129, a, 1.6);
  }

  @override
  bool shouldRepaint(_RangeNeedle old) => old.at != at;
}

class _RangeCard extends CustomPainter {
  const _RangeCard(this.km, this.scaler);
  final double? km;
  final TextScaler scaler;

  @override
  void paint(Canvas canvas, Size size) {
    final face = _Range.face;
    _card(canvas, face, _Range.pivot, 96);
    // Under the number, so that its edge does not cut a digit in two.
    _glare(canvas, face, Offset.zero & size);
    TextPainter word(String s, double size, double weight) => TextPainter(
      textDirection: TextDirection.ltr,
      textScaler: scaler,
      text: TextSpan(
        text: s,
        style: mona(
          size,
          weight: weight,
          width: 100,
          spacing: -size * .03,
          color: steelInk,
        ),
      ),
    )..layout();
    final n = word(km == null ? '—' : km!.toStringAsFixed(1), 42, 660);
    final unit = word('km', 18, 600);
    final left = 109 - (n.width + 5 + unit.width) / 2;
    final line = 130.0;
    n.paint(
      canvas,
      Offset(
        left,
        line - n.computeDistanceToActualBaseline(TextBaseline.alphabetic),
      ),
    );
    unit.paint(
      canvas,
      Offset(
        left + n.width + 5,
        line - unit.computeDistanceToActualBaseline(TextBaseline.alphabetic),
      ),
    );
    n.dispose();
    unit.dispose();
  }

  @override
  bool shouldRepaint(_RangeCard old) => old.km != km || old.scaler != scaler;
}

class BatteryDial extends StatelessWidget {
  const BatteryDial({
    super.key,
    this.percent,
    this.charging = false,
    this.kick,
  });
  final int? percent;
  final bool charging;
  final Object? kick;

  @override
  Widget build(BuildContext context) => Stack(
    fit: StackFit.expand,
    children: [
      RepaintBoundary(
        child: CustomPaint(painter: _BatteryFace(Machined.of(context))),
      ),
      Needle(
        value: (percent ?? 0) / 100,
        kick: kick,
        painter: (at) => _BatteryNeedle(at),
      ),
      CustomPaint(
        painter: _BatteryCard(
          percent,
          charging,
          MediaQuery.textScalerOf(context),
        ),
      ),
    ],
  );
}

abstract final class _Battery {
  static const pivot = Offset(56, 74), sweep = .98, low = .15;
  static double angle(double v) => sweep * (2 * v - 1);
  static Path get face =>
      Path()
        ..addOval(Rect.fromCircle(center: const Offset(56, 56), radius: 49.6));
}

class _BatteryFace extends CustomPainter {
  final Machined parts;
  const _BatteryFace(this.parts);

  @override
  void paint(Canvas canvas, Size size) {
    parts.draw(canvas, 'battery', Offset.zero & size);
    // The last 15 percent are marked in the signal colour.
    canvas.drawArc(
      Rect.fromCircle(center: _Battery.pivot, radius: 55.5),
      _Battery.angle(0) - math.pi / 2,
      2 * _Battery.sweep * _Battery.low,
      false,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3.4
        ..color = signal,
    );
    for (var i = 0; i <= 20; i++) {
      final a = _Battery.angle(i / 20);
      final way = Offset(math.sin(a), -math.cos(a));
      final long = i % 5 == 0;
      canvas.drawLine(
        _Battery.pivot + way * 58,
        _Battery.pivot + way * (long ? 48.5 : 53),
        Paint()
          ..color = steelInk
          ..strokeWidth = long ? 1.6 : .85,
      );
    }
  }

  @override
  bool shouldRepaint(_BatteryFace old) => false;
}

class _BatteryNeedle extends CustomPainter {
  _BatteryNeedle(this.at) : super(repaint: at);
  final Animation<double> at;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.clipPath(_Battery.face);
    final a = _Battery.angle(at.value.clamp(-.03, 1.03));
    _pointer(canvas, _Battery.pivot, 18, 55, a, 1.3);
  }

  @override
  bool shouldRepaint(_BatteryNeedle old) => old.at != at;
}

class _BatteryCard extends CustomPainter {
  const _BatteryCard(this.percent, this.charging, this.scaler);
  final int? percent;
  final bool charging;
  final TextScaler scaler;

  @override
  void paint(Canvas canvas, Size size) {
    final face = _Battery.face;
    _card(canvas, face, _Battery.pivot, 40);
    // Under the number, so that its edge does not cut a digit in two.
    _glare(canvas, face, Offset.zero & size);
    _text(
      canvas,
      percent == null ? '—' : '$percent%',
      const Offset(56, 63),
      mona(24, weight: 660, width: 96, spacing: -.6, color: steelInk),
      scaler: scaler,
    );
    if (charging) {
      canvas.save();
      canvas.translate(50.5, 79);
      const Bolt(signal).paint(canvas, const Size(11, 18));
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(_BatteryCard old) =>
      old.percent != percent ||
      old.charging != charging ||
      old.scaler != scaler;
}

/// Number wheels behind a window. The last one counts tenths.
class Counter extends StatelessWidget {
  const Counter(this.km, {super.key});
  final double? km;

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
    key: ValueKey(km == null),
    tween: Tween(begin: 0, end: 1),
    duration: Duration(
      milliseconds: MediaQuery.disableAnimationsOf(context) ? 0 : 1500,
    ),
    curve: Curves.easeOutCubic,
    builder: (_, t, _) =>
        CustomPaint(painter: _CounterPainter(Machined.of(context), km, t)),
  );
}

class _CounterPainter extends CustomPainter {
  final Machined parts;
  const _CounterPainter(this.parts, this.km, this.reveal);
  final double? km;
  final double reveal;

  @override
  void paint(Canvas canvas, Size size) {
    parts.draw(canvas, 'counter', Offset.zero & size);
    final digits = km == null ? '     ' : odometerDigits(km!).padLeft(5, '0');
    final window = Rect.fromLTRB(5.2, 5.2, size.width - 5.2, size.height - 5.2);
    canvas.save();
    canvas.clipRRect(
      RRect.fromRectAndRadius(window, const Radius.circular(2.2)),
    );
    final cell = window.width / digits.length;
    for (var i = 0; i < digits.length; i++) {
      final tenths = i == digits.length - 1;
      final wheel = Rect.fromLTWH(
        window.left + cell * i,
        window.top,
        cell,
        window.height,
      ).deflate(.45);
      canvas.drawRect(
        wheel,
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: tenths
                ? const [
                    Color(0xff6d675b),
                    Color(0xfff3eddd),
                    Color(0xffe9e2cf),
                    Color(0xff59544a),
                  ]
                : const [
                    Color(0xff060606),
                    Color(0xff34343a),
                    Color(0xff232327),
                    Color(0xff040404),
                  ],
            stops: const [0, .38, .62, 1],
          ).createShader(wheel),
      );
      final end = int.tryParse(digits[i]);
      if (end == null) continue;
      canvas.save();
      canvas.clipRect(wheel);
      // Wheels to the right turn further, as they do on a real counter.
      final travel = (1 - reveal) * (1.4 + i * 1.7);
      final whole = travel.floor();
      for (var row = 0; row <= 1; row++) {
        _text(
          canvas,
          '${(end - whole - row) % 10}',
          Offset(
            wheel.center.dx,
            wheel.center.dy + (travel - whole - row) * window.height,
          ),
          mona(
            20,
            weight: 640,
            width: 96,
            color: tenths ? steelInk : const Color(0xfff5f1e6),
          ),
        );
      }
      canvas.restore();
    }
    // The frame throws a shadow on the wheels.
    canvas.drawRect(
      window,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0x8c000000), Color(0x00000000)],
          stops: [0, .28],
        ).createShader(window),
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(_CounterPainter old) =>
      old.km != km || old.reveal != reveal;
}
