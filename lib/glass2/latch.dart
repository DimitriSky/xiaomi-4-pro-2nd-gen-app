import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

import '../appearance.dart';
import '../feedback.dart';
import '../glass_motion.dart';
import 'look.dart';

const latchHeight = 84.0;

/// One lens for every motor action. It rests left when locked and right when
/// unlocked. With no known state it widens into a single Reconnect button.
/// It moves on request, but only a verified readback confirms and glows.
class Latch extends StatefulWidget {
  const Latch({
    super.key,
    required this.locked,
    required this.busy,
    required this.reading,
    required this.stage,
    required this.succeeded,
    required this.drag,
    required this.onLock,
    required this.onUnlock,
    required this.onReconnect,
    this.lockLight = true,
    this.unlockLight = true,
  });
  final bool? locked;
  final bool busy, reading, succeeded, lockLight, unlockLight;
  final String? stage;
  final ValueNotifier<double> drag;
  final VoidCallback onLock, onUnlock, onReconnect;

  @override
  State<Latch> createState() => LatchState();
}

class LatchState extends State<Latch> with TickerProviderStateMixin {
  static const threshold = .7;
  static const _inset = 6.0;
  final _shader = Glass2.instance?.latch.fragmentShader();
  final _feedback = SlideFeedback();
  final _label = Inscription();
  late final _flash = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1500),
    value: 1,
  );
  late final _swap = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 240),
    value: 1,
  );
  double? _origin; // pointer position when a slide began
  double _slide = 0; // 0 at the resting end, 1 at the far end
  bool _nudge = false;
  bool? _request; // the state asked for, until the scooter answers
  String _shown = '', _next = '';

  bool get wide => widget.locked == null || (widget.reading && widget.busy);
  bool get flashing => _flash.value < .62;
  double get glow => _flash.isAnimating ? 1 - _flash.value : 0;

  @override
  void didUpdateWidget(Latch oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.busy != widget.busy && widget.busy) _cancel(quiet: true);
    if (!widget.busy && (oldWidget.busy || oldWidget.locked != widget.locked)) {
      _request = null;
      if (widget.drag.value != 0) widget.drag.value = 0;
    }
    if (widget.locked != null &&
        !widget.busy &&
        widget.succeeded &&
        (oldWidget.busy || oldWidget.locked != widget.locked)) {
      _flash.forward(from: 0);
    } else if (widget.busy || widget.locked == null) {
      _flash.value = 1;
    }
  }

  @override
  void dispose() {
    _feedback.reset();
    _flash.dispose();
    _swap.dispose();
    _label.dispose();
    _shader?.dispose();
    super.dispose();
  }

  void _cancel({bool quiet = false}) {
    if (_origin == null) return;
    quiet ? _feedback.reset() : _feedback.cancel();
    setState(() {
      _origin = null;
      _slide = 0;
    });
    if (!widget.busy) widget.drag.value = 0;
  }

  void _start(DragStartDetails details, double lens, double height) {
    if (widget.busy || wide) return;
    if ((details.localPosition.dx - lens).abs() > height * .85) return;
    _origin = details.globalPosition.dx;
    _feedback.start();
  }

  void _move(DragUpdateDetails details, double travel) {
    if (_origin == null || travel <= 0) return;
    final sign = widget.locked! ? 1 : -1;
    final value = ((details.globalPosition.dx - _origin!) * sign / travel)
        .clamp(0.0, 1.0);
    if (value == _slide) return;
    setState(() => _slide = value);
    if (widget.locked!) widget.drag.value = value;
    _feedback.update(value, armed: value >= threshold);
  }

  void _end() {
    if (_origin == null) return;
    if (_slide < threshold) return _cancel();
    _origin = null;
    _feedback.confirmUnlock();
    widget.locked! ? _unlock() : _lock();
  }

  void _unlock() {
    setState(() {
      _slide = 0;
      _request = false;
    });
    widget.drag.value = 1;
    widget.onUnlock();
  }

  void _lock() {
    setState(() {
      _slide = 0;
      _request = true;
    });
    widget.onLock();
  }

  Future<void> _tap() async {
    if (widget.busy || _origin != null) return;
    if (wide) {
      MagneticSound.stage.play();
      Pulse.tap.play();
      return widget.onReconnect();
    }
    if (widget.locked == false) {
      MagneticSound.stage.play();
      Pulse.firm.play();
      return _lock();
    }
    // A tap must never unlock. Show the way instead.
    Pulse.tap.play();
    if (_nudge) return;
    setState(() => _nudge = true);
    await Future<void>.delayed(const Duration(milliseconds: 130));
    if (mounted) setState(() => _nudge = false);
  }

  String get _text {
    if (widget.busy) return widget.stage ?? 'Please wait…';
    if (flashing) return widget.locked == true ? 'Locked' : 'Unlocked';
    return widget.locked == true ? 'Slide to unlock' : 'Lock motor';
  }

  void _write(String text) {
    if (_next == text) return;
    final first = _next.isEmpty;
    _next = text;
    if (first || MediaQuery.disableAnimationsOf(context)) {
      _shown = text;
      return;
    }
    _swap.forward(from: 0);
  }

  @override
  Widget build(BuildContext context) {
    final f = context.finish;
    final day = f.day;
    final still = MediaQuery.disableAnimationsOf(context);
    return Semantics(
      button: true,
      enabled: !widget.busy,
      label: widget.busy
          ? widget.stage
          : wide
          ? 'Reconnect'
          : widget.locked!
          ? 'Unlock motor'
          : 'Lock motor',
      onTap: widget.busy
          ? null
          : wide
          ? widget.onReconnect
          : widget.locked!
          ? _unlock
          : _lock,
      excludeSemantics: true,
      child: SizedBox(
        height: latchHeight,
        child: LayoutBuilder(
          builder: (context, box) {
            final size = Size(box.maxWidth, latchHeight);
            const height = latchHeight - 2 * _inset;
            final travel = size.width - height - 2 * _inset;
            return AnimatedBuilder(
              animation: Listenable.merge([_flash, _swap]),
              builder: (context, _) {
                _write(_text);
                if (_swap.value > .5) _shown = _next;
                final resting = (_request ?? widget.locked) != false;
                final target = wide
                    ? .5
                    : resting
                    ? (_nudge ? .10 : _slide)
                    : 1 - _slide;
                final toWarm = _request == null
                    ? widget.locked != false
                    : _request == false;
                final light = _LatchLight(
                  // Connecting is neutral. Warm light always means unlocking.
                  from: Glow.of(wide || !toWarm, day),
                  hint: Glow.of(wide || !toWarm, day),
                  trail: wide
                      ? 0
                      : widget.busy
                      ? 1
                      : 0,
                  glow: wide
                      ? 0
                      : widget.busy
                      ? 1
                      : (widget.locked!
                                ? widget.unlockLight
                                : widget.lockLight) &&
                            !flashing
                      ? .8
                      : 0,
                );
                return TweenAnimationBuilder<_LatchLight>(
                  tween: _LatchTween(end: light),
                  duration: Duration(milliseconds: still ? 0 : 420),
                  curve: Curves.easeOutCubic,
                  builder: (context, light, _) => GlassMotion(
                    position: target,
                    fill: wide ? 1 : 0,
                    scanning: widget.busy,
                    builder: (pose) =>
                        _body(context, size, travel, height, pose, light),
                  ),
                );
              },
            );
          },
        ),
      ),
    );
  }

  Widget _body(
    BuildContext context,
    Size size,
    double travel,
    double height,
    GlassPose pose,
    _LatchLight light,
  ) {
    final f = context.finish;
    final open = pose.fill;
    final speed = (pose.speed * .03).clamp(0.0, .18);
    final press = pose.press * (wide ? .25 : 1);
    final squash = 1 + .05 * press - speed * .5;
    final w = ui.lerpDouble(
      height * (1 + .05 * press + speed),
      size.width - 2 * _inset,
      open,
    )!;
    final h = height * squash;
    final x = ui.lerpDouble(
      _inset + height / 2 + travel * pose.position,
      size.width / 2,
      open,
    )!;
    final rest = widget.locked != false;
    final fade = (_swap.value * 2 - 1).abs();
    final slid = _request == null ? _slide : 0.0;
    _label.layout(
      size,
      wide ? '' : _shown,
      Rect.fromLTRB(
        (_request ?? widget.locked) != false ? height + 16 : 22,
        0,
        size.width - ((_request ?? widget.locked) != false ? 22 : height + 16),
        size.height,
      ),
      MediaQuery.textScalerOf(context),
    );
    // While a slide is in progress the channel fills behind the lens.
    final trail = math.max(light.trail, slid == 0 ? 0.0 : pose.position);
    final flash = _flash.isAnimating
        ? Curves.easeOut.transform(1 - _flash.value)
        : 0.0;
    final flashColor = Glow.of(widget.locked, f.day);
    return Stack(
      clipBehavior: Clip.none,
      children: [
        if (flash > 0)
          Positioned.fill(
            left: -40,
            top: -40,
            right: -40,
            bottom: -40,
            child: IgnorePointer(
              child: CustomPaint(painter: LatchHalo(flash, flashColor, f.day)),
            ),
          ),
        Positioned.fill(
          child: CustomPaint(
            painter: _LatchPainter(
              shader: _shader,
              label: _label.image ?? Glass2.instance?.blank,
              finish: f,
              values: [
                size.width,
                size.height,
                x,
                size.height / 2 + 1.5 * press,
                w,
                h,
                f.day ? 1 : 0,
                ...rgb(flash > 0 ? flashColor : light.from),
                ...rgb(light.hint),
                flash > 0 ? math.max(trail, flash) : trail,
                (_request ?? widget.locked) == true && slid == 0 ? 1 : 0,
                light.glow,
                widget.busy ? (pose.phase / (math.pi * 2.6)) % 1 : -1,
                fade * (1 - open) * (1 - .7 * slid),
                pose.lamp.dx,
                pose.lamp.dy,
                pose.power,
                flash,
              ],
            ),
          ),
        ),
        if (open < 1)
          Positioned(
            left: x - 13,
            top: size.height / 2 - 14 + 1.5 * press,
            child: IgnorePointer(
              child: Opacity(
                opacity: 1 - open,
                child: CustomPaint(
                  size: const Size(26, 28),
                  painter: Padlock(pose.position.clamp(0, 1), f.text),
                ),
              ),
            ),
          ),
        if (open > .5)
          Positioned.fill(
            left: 28,
            right: 28,
            child: IgnorePointer(
              child: Opacity(
                opacity: (open * 2 - 1).clamp(0, 1),
                child: Center(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Row(
                      children: [
                        Icon(Icons.bluetooth_rounded, size: 21, color: f.text),
                        const SizedBox(width: 9),
                        Text(
                          widget.busy
                              ? widget.stage ?? 'Connecting…'
                              : 'Reconnect',
                          style: mona(17, weight: 600, color: f.text),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        Positioned.fill(
          child: Listener(
            onPointerCancel: (_) => _cancel(),
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              dragStartBehavior: DragStartBehavior.down,
              onTap: widget.busy ? null : _tap,
              onHorizontalDragStart: widget.busy || wide
                  ? null
                  : (e) => _start(
                      e,
                      _inset + height / 2 + (rest ? 0 : travel),
                      height,
                    ),
              onHorizontalDragUpdate: (e) => _move(e, travel),
              onHorizontalDragEnd: (_) => _end(),
              onHorizontalDragCancel: _cancel,
            ),
          ),
        ),
      ],
    );
  }
}

class _LatchLight {
  const _LatchLight({
    required this.from,
    required this.hint,
    required this.trail,
    required this.glow,
  });
  final Color from, hint;
  final double trail, glow;

  @override
  bool operator ==(Object other) =>
      other is _LatchLight &&
      other.from == from &&
      other.hint == hint &&
      other.trail == trail &&
      other.glow == glow;
  @override
  int get hashCode => Object.hash(from, hint, trail, glow);
}

class _LatchTween extends Tween<_LatchLight> {
  _LatchTween({super.end});
  @override
  _LatchLight lerp(double t) => _LatchLight(
    from: Color.lerp(begin!.from, end!.from, t)!,
    hint: Color.lerp(begin!.hint, end!.hint, t)!,
    trail: ui.lerpDouble(begin!.trail, end!.trail, t)!,
    glow: ui.lerpDouble(begin!.glow, end!.glow, t)!,
  );
}

class _LatchPainter extends CustomPainter {
  const _LatchPainter({
    required this.shader,
    required this.label,
    required this.finish,
    required this.values,
  });
  final ui.FragmentShader? shader;
  final ui.Image? label;
  final Finish finish;
  final List<double> values;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    if (shader == null || label == null) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(rect, Radius.circular(size.height / 2)),
        Paint()..color = finish.surface,
      );
      return;
    }
    shader!
      ..floats(values)
      ..setImageSampler(0, label!);
    canvas.drawRect(rect, Paint()..shader = shader);
  }

  @override
  bool shouldRepaint(_LatchPainter old) => true;
}

/// Light leaving the latch after the scooter confirms.
class LatchHalo extends CustomPainter {
  const LatchHalo(this.power, this.color, this.day);
  final double power;
  final Color color;
  final bool day;

  @override
  void paint(Canvas canvas, Size size) {
    final track = (Offset.zero & size).deflate(40);
    final pill = RRect.fromRectAndRadius(
      track,
      Radius.circular(track.height / 2),
    );
    final p = Paint()..style = PaintingStyle.stroke;
    for (final (width, blur, alpha) in [
      (26.0, 20.0, .55),
      (9.0, 7.0, .60),
      (1.5, 0.0, .90),
    ]) {
      p
        ..strokeWidth = width
        ..maskFilter = blur == 0
            ? null
            : MaskFilter.blur(BlurStyle.normal, blur)
        ..color = color.withValues(alpha: alpha * power * (day ? .7 : 1));
      canvas.drawRRect(pill, p);
    }
  }

  @override
  bool shouldRepaint(LatchHalo old) => old.power != power || old.color != color;
}

/// A shackle that lifts and turns as the lens travels.
class Padlock extends CustomPainter {
  const Padlock(this.open, this.color);
  final double open;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / 26, size.height / 28);
    final body = RRect.fromLTRBR(3.5, 12, 22.5, 26, const Radius.circular(4.6));
    canvas.drawPath(
      Path()
        ..fillType = PathFillType.evenOdd
        ..addRRect(body)
        ..addOval(Rect.fromCircle(center: const Offset(13, 19), radius: 2.1)),
      Paint()..color = color,
    );
    // The bolt lets go first, then the shackle swings on its left leg.
    final lift = Curves.easeOut.transform((open * 1.6).clamp(0, 1)) * 2.4;
    canvas.save();
    canvas.translate(8, 13 - lift);
    canvas.rotate(-.34 * Curves.easeInOut.transform(open));
    canvas.translate(-8, -13);
    canvas.drawPath(
      Path()
        ..moveTo(18, 12)
        ..lineTo(18, 8)
        ..arcToPoint(
          const Offset(8, 8),
          radius: const Radius.circular(5),
          clockwise: false,
        )
        ..lineTo(8, 13 + lift),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.7
        ..strokeCap = StrokeCap.round
        ..color = color,
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(Padlock old) => old.open != open || old.color != color;
}

/// The label as a texture, so the lens can bend the real letters.
class Inscription {
  ui.Image? image;
  Object? _key;

  void layout(Size size, String text, Rect area, TextScaler scaler) {
    final key = (size, text, area, scaler);
    if (_key == key || Glass2.instance == null) return;
    _key = key;
    image?.dispose();
    const density = 3.0;
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder)..scale(density);
    final mark = TextPainter(
      textDirection: TextDirection.ltr,
      textScaler: scaler,
      maxLines: 1,
      text: TextSpan(
        text: text,
        style: mona(17, weight: 560, color: Colors.white),
      ),
    )..layout();
    final scale = math.min(1.0, area.width / math.max(1, mark.width));
    canvas.translate(area.center.dx, area.center.dy);
    canvas.scale(scale);
    mark.paint(canvas, Offset(-mark.width / 2, -mark.height / 2));
    mark.dispose();
    final picture = recorder.endRecording();
    image = picture.toImageSync(
      (size.width * density).ceil(),
      (size.height * density).ceil(),
    );
    picture.dispose();
  }

  void dispose() => image?.dispose();
}
