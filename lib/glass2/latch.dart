import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

import '../appearance.dart';
import '../feedback.dart';
import '../glass_motion.dart';
import '../instrument/parts.dart';
import 'look.dart';

/// The channel height. The wide latch has the proportions of the first glass
/// theme: a taller bar with a handle that fills half of it.
double latchHeight(bool wide) => wide ? 96 : 84;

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
    this.wideHandle = false,
    this.fillUnlocked = false,
    this.preview = false,
  });
  final bool? locked;
  final bool busy, reading, succeeded, lockLight, unlockLight;

  /// Handle shape, and whether an unlocked latch becomes one large button.
  final bool wideHandle, fillUnlocked;

  /// A practice latch in Settings. It is announced as such.
  final bool preview;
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
  int _touches = 0; // fingers on the bar now
  bool _single = false; // one finger touched the bar and has not slid
  bool _canStart = false; // grip taken in the current motor state
  bool _nudge = false;
  bool? _request; // the state asked for, until the scooter answers
  String _shown = '', _next = '';

  /// No verified state to show: the lens covers the bar and offers Reconnect.
  bool get searching =>
      widget.locked == null || (widget.reading && widget.busy);

  /// Unlocked, and the lens is one large Lock button until it is pressed.
  bool get filled =>
      widget.fillUnlocked && widget.locked == false && _request == null;
  bool get open => searching || filled;
  bool get flashing => _flash.value < .62;
  double get glow => _flash.isAnimating ? 1 - _flash.value : 0;

  @override
  void didUpdateWidget(Latch oldWidget) {
    super.didUpdateWidget(oldWidget);
    // A background status update can change which action the bar offers.
    // Releasing a finger from the previous state must not invoke the new one.
    if (oldWidget.busy != widget.busy || oldWidget.locked != widget.locked) {
      _single = false;
      _canStart = false;
      _nudge = false;
      _cancel(quiet: true);
    }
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

  void _start(DragStartDetails details) {
    if (!_canStart || widget.busy || open) return;
    _nudge = false;
    _origin = details.globalPosition.dx;
    _single = false;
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
    // A palm that lifts after a slide is not a request to lock again.
    if (widget.busy || _origin != null || !_single) return;
    if (searching) {
      Tactile.click();
      return widget.onReconnect();
    }
    if (widget.locked == false) {
      Tactile.click(Pulse.firm);
      return _lock();
    }
    // A tap must never unlock. Show the way instead.
    MagneticSound.touch.play();
    Pulse.tap.play();
    if (_nudge) return;
    setState(() => _nudge = true);
    await Future<void>.delayed(const Duration(milliseconds: 130));
    if (mounted && _nudge) setState(() => _nudge = false);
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
    final action = widget.busy
        ? widget.stage ?? 'Please wait…'
        : searching
        ? 'Reconnect'
        : widget.locked!
        ? 'Unlock motor'
        : 'Lock motor';
    return Semantics(
      button: true,
      enabled: !widget.busy,
      label: widget.preview ? 'Practice: $action' : action,
      onTap: widget.busy
          ? null
          : searching
          ? widget.onReconnect
          : widget.locked!
          ? _unlock
          : _lock,
      excludeSemantics: true,
      child: SizedBox(
        height: latchHeight(widget.wideHandle),
        child: LayoutBuilder(
          builder: (context, box) {
            final size = Size(box.maxWidth, latchHeight(widget.wideHandle));
            final height = size.height - 2 * _inset;
            final handle = Size(
              widget.wideHandle ? (size.width - 2 * _inset) / 2 : height,
              height,
            );
            final travel = size.width - handle.width - 2 * _inset;
            final visual = AnimatedBuilder(
              animation: Listenable.merge([_flash, _swap]),
              builder: (context, _) {
                _write(_text);
                if (_swap.value > .5) _shown = _next;
                final resting = (_request ?? widget.locked) != false;
                final target = open
                    ? .5
                    : resting
                    ? (_nudge ? .10 : _slide)
                    : 1 - _slide;
                final toWarm = _request == null
                    ? widget.locked != false
                    : _request == false;
                final light = _LatchLight(
                  // Connecting is neutral. Warm light always means unlocking.
                  from: Glow.of(searching || !toWarm, day),
                  hint: Glow.of(searching || !toWarm, day),
                  trail: searching
                      ? 0
                      : widget.busy
                      ? 1
                      : 0,
                  glow: searching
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
                    fill: open ? 1 : 0,
                    scanning: widget.busy,
                    builder: (pose) =>
                        _body(context, size, travel, handle, pose, light),
                  ),
                );
              },
            );
            return _input(context, handle.width, travel, visual);
          },
        ),
      ),
    );
  }

  // Keep the recognizers mounted above the changing paint layers. Removing
  // the halo or full-width label must never dispose a drag in progress.
  Widget _input(
    BuildContext context,
    double width,
    double travel,
    Widget child,
  ) {
    final grip = _inset + width / 2 + (widget.locked != false ? 0 : travel);
    final reach = width / 2 + 26;
    return Listener(
      onPointerDown: (_) => _single = _touches++ == 0,
      onPointerUp: (_) => _touches--,
      onPointerCancel: (_) => _touches--,
      child: RawGestureDetector(
        behavior: HitTestBehavior.opaque,
        gestures: {
          _HandleDrag: GestureRecognizerFactoryWithHandlers<_HandleDrag>(
            _HandleDrag.new,
            (drag) => drag
              ..grips = ((at) =>
                  !widget.busy && !open && (at.dx - grip).abs() <= reach)
              ..dragStartBehavior = DragStartBehavior.down
              ..gestureSettings = MediaQuery.maybeGestureSettingsOf(context)
              ..onDown = ((_) => _canStart = true)
              ..onStart = _start
              ..onUpdate = ((e) => _move(e, travel))
              ..onEnd = ((_) => _end())
              ..onInterrupt = _cancel
              ..onCancel = _cancel,
          ),
        },
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: widget.busy ? null : _tap,
          child: child,
        ),
      ),
    );
  }

  Widget _body(
    BuildContext context,
    Size size,
    double travel,
    Size handle,
    GlassPose pose,
    _LatchLight light,
  ) {
    final f = context.finish;
    final spread = pose.fill;
    final wide = widget.wideHandle;
    final speed = (pose.speed * .03).clamp(0.0, .18);
    final press = pose.press * (open ? .25 : 1);
    final squash = 1 + .05 * press - speed * .5;
    final w = ui.lerpDouble(
      handle.width *
          (wide ? 1 + .018 * press + speed * .45 : 1 + .05 * press + speed),
      size.width - 2 * _inset,
      spread,
    )!;
    final h = handle.height * squash;
    final x = ui.lerpDouble(
      _inset + handle.width / 2 + travel * pose.position,
      size.width / 2,
      spread,
    )!;
    // Metal does not give. The knob stops at the ends of its slot.
    final knob = ui.lerpDouble(
      _inset + handle.width / 2 + travel * pose.position.clamp(0.0, 1.0),
      size.width / 2,
      spread,
    )!;
    final fade = (_swap.value * 2 - 1).abs();
    final slid = _request == null ? _slide : 0.0;
    final left = (_request ?? widget.locked) != false;
    final near = handle.width + (wide ? 12.0 : 16.0), far = wide ? 16.0 : 22.0;
    _label.layout(size, [
      if (!open)
        (
          text: _shown,
          icon: null,
          area: Rect.fromLTRB(
            left ? near : far,
            0,
            size.width - (left ? far : near),
            size.height,
          ),
        ),
    ], MediaQuery.textScalerOf(context));
    // While a slide is in progress the channel fills behind the lens.
    final trail = math.max(light.trail, slid == 0 ? 0.0 : pose.position);
    final flash = _flash.isAnimating
        ? Curves.easeOut.transform(1 - _flash.value)
        : 0.0;
    final flashColor = Glow.of(widget.locked, f.day);
    return Stack(
      clipBehavior: Clip.none,
      children: [
        if (flash > 0 && !f.steel)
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
            painter: f.steel
                ? SteelLatch(
                    x: knob,
                    width: ui.lerpDouble(
                      handle.width,
                      size.width - 2 * _inset,
                      spread,
                    )!,
                    // Nothing is known to be on until the scooter says so.
                    open: widget.locked == null || (searching && spread > 0)
                        ? 0
                        : spread > 0
                        ? spread
                        : pose.position * 14,
                    label: _label.image,
                    ink: fade * (1 - spread),
                    flash: widget.locked == false ? flash : 0,
                    phase: widget.busy
                        ? (pose.phase / (math.pi * 2.6)) % 1
                        : -1,
                    press: press,
                  )
                : _LatchPainter(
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
                      fade * (1 - spread) * (1 - .7 * slid),
                      pose.lamp.dx,
                      pose.lamp.dy,
                      pose.power,
                      flash,
                      0,
                      // The large Lock button counts as wide until it has shrunk.
                      wide ? 1 : spread,
                    ],
                  ),
          ),
        ),
        if (spread < 1)
          Positioned(
            left: (f.steel ? knob : x) - 13,
            top: size.height / 2 - 14 + 1.5 * press,
            child: IgnorePointer(
              child: Opacity(
                opacity: 1 - spread,
                child: CustomPaint(
                  size: const Size(26, 28),
                  painter: Padlock(pose.position.clamp(0, 1), f.text),
                ),
              ),
            ),
          ),
        if (spread > .5)
          Positioned.fill(
            left: 28,
            right: 28,
            child: IgnorePointer(
              child: Opacity(
                opacity: (spread * 2 - 1).clamp(0, 1),
                child: Center(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Row(
                      children: [
                        if (searching)
                          Icon(Icons.bluetooth_rounded, size: 21, color: f.text)
                        else
                          CustomPaint(
                            size: const Size(24, 26),
                            painter: Padlock(1, f.text),
                          ),
                        SizedBox(width: searching ? 9 : 13),
                        Opacity(
                          opacity: searching ? 1 : fade,
                          child: Text(
                            searching
                                ? widget.busy
                                      ? widget.stage ?? 'Connecting…'
                                      : 'Reconnect'
                                : _shown,
                            style: mona(17, weight: 600, color: f.text),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

/// Follows only the finger that took the handle. By default the newest touch
/// wins, so a palm brushing the bar would freeze the handle half way.
class _HandleDrag extends HorizontalDragGestureRecognizer {
  bool Function(Offset position)? grips;

  /// The system took the touch away. This must not count as letting go.
  VoidCallback? onInterrupt;
  int? _finger;

  @override
  bool isPointerAllowed(PointerEvent event) =>
      _finger == null &&
      (grips?.call(event.localPosition) ?? false) &&
      super.isPointerAllowed(event);

  @override
  void addAllowedPointer(PointerDownEvent event) {
    _finger = event.pointer;
    super.addAllowedPointer(event);
  }

  @override
  void handleNonAllowedPointer(PointerDownEvent event) {
    // Other touches leave the current slide alone.
  }

  @override
  void handleEvent(PointerEvent event) {
    if (event is PointerCancelEvent) onInterrupt?.call();
    super.handleEvent(event);
  }

  @override
  void didStopTrackingLastPointer(int pointer) {
    _finger = null;
    super.didStopTrackingLastPointer(pointer);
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

typedef Engraving = ({String text, IconData? icon, Rect area});

/// Labels as a texture, so the lens can bend the real letters.
class Inscription {
  ui.Image? image;
  List<Object>? _key;

  void layout(
    Size size,
    List<Engraving> marks,
    TextScaler scaler, {
    double fontSize = 17,
  }) {
    final key = [size, scaler, fontSize, ...marks];
    if (listEquals(_key, key) || Glass2.instance == null) return;
    _key = key;
    image?.dispose();
    const density = 3.0;
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder)..scale(density);
    for (final mark in marks) {
      _engrave(canvas, mark, scaler, fontSize);
    }
    final picture = recorder.endRecording();
    image = picture.toImageSync(
      (size.width * density).ceil(),
      (size.height * density).ceil(),
    );
    picture.dispose();
  }

  void _engrave(
    Canvas canvas,
    Engraving mark,
    TextScaler scaler,
    double fontSize,
  ) {
    TextPainter painter(String text, TextStyle style) => TextPainter(
      textDirection: TextDirection.ltr,
      textScaler: scaler,
      maxLines: 1,
      text: TextSpan(text: text, style: style),
    )..layout();
    final word = painter(
      mark.text,
      mona(fontSize, weight: 560, color: Colors.white),
    );
    final icon = mark.icon == null
        ? null
        : painter(
            String.fromCharCode(mark.icon!.codePoint),
            TextStyle(
              fontFamily: mark.icon!.fontFamily,
              package: mark.icon!.fontPackage,
              fontSize: fontSize * 1.2,
              color: Colors.white,
            ),
          );
    final lead = icon == null ? 0.0 : icon.width + fontSize * .5;
    final width = lead + word.width;
    canvas.save();
    canvas.translate(mark.area.center.dx, mark.area.center.dy);
    canvas.scale(math.min(1.0, mark.area.width / math.max(1, width)));
    icon?.paint(canvas, Offset(-width / 2, -icon.height / 2));
    word.paint(canvas, Offset(lead - width / 2, -word.height / 2));
    canvas.restore();
    word.dispose();
    icon?.dispose();
  }

  void dispose() => image?.dispose();
}

/// One of a few, in the material of the latch. The lens slides along
/// the channel and reads the option beneath it. Drag it or tap an option.
class Choice<T> extends StatefulWidget {
  const Choice({
    super.key,
    required this.options,
    required this.value,
    required this.onChanged,
    this.height = 58,
  });
  final List<(T, String, IconData?)> options;
  final T? value;
  final ValueChanged<T> onChanged;
  final double height;

  @override
  State<Choice<T>> createState() => _ChoiceState<T>();
}

class _ChoiceState<T> extends State<Choice<T>> {
  static const _inset = 4.0;
  final _shader = Glass2.instance?.latch.fragmentShader();
  final _label = Inscription();
  double? _held; // lens position while a finger moves it

  int get _index => widget.options.indexWhere((o) => o.$1 == widget.value);

  @override
  void dispose() {
    _label.dispose();
    _shader?.dispose();
    super.dispose();
  }

  void _choose(int index) {
    if (index != _index) widget.onChanged(widget.options[index].$1);
  }

  @override
  Widget build(BuildContext context) {
    final f = context.finish;
    final n = widget.options.length;
    return LayoutBuilder(
      builder: (context, box) {
        final size = Size(box.maxWidth, widget.height);
        final cell = (size.width - 2 * _inset) / n;
        _label.layout(
          size,
          [
            for (final (i, (_, text, icon)) in widget.options.indexed)
              (
                text: text,
                icon: icon,
                area: Rect.fromLTWH(
                  _inset + cell * i + 21,
                  0,
                  cell - 42,
                  size.height,
                ),
              ),
          ],
          MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.5),
          fontSize: 15,
        );
        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          excludeFromSemantics: true,
          onTapUp: (e) =>
              _choose(((e.localPosition.dx - _inset) ~/ cell).clamp(0, n - 1)),
          onHorizontalDragUpdate: _index < 0
              ? null
              : (e) => setState(
                  () => _held = ((_held ?? _index) + e.delta.dx / cell).clamp(
                    0,
                    n - 1,
                  ),
                ),
          onHorizontalDragEnd: (_) {
            final at = _held?.round();
            setState(() => _held = null);
            if (at != null) _choose(at);
          },
          onHorizontalDragCancel: () => setState(() => _held = null),
          child: GlassMotion(
            position: _held ?? _index.toDouble().clamp(0, n - 1),
            // With nothing chosen yet, the lens stays out of the way.
            fill: _index < 0 ? 0 : 1,
            builder: (pose) {
              final speed = (pose.speed * .02).clamp(0.0, .09);
              final w = cell * (1 + .02 * pose.press + speed);
              final h =
                  (size.height - 2 * _inset) *
                  (1 + .05 * pose.press - speed) *
                  pose.fill;
              return CustomPaint(
                size: size,
                painter: f.steel
                    ? SteelChoice(
                        x:
                            _inset +
                            1 +
                            cell * (.5 + pose.position.clamp(0.0, n - 1.0)) -
                            (pose.position / math.max(1, n - 1)).clamp(
                                  0.0,
                                  1.0,
                                ) *
                                2,
                        width: cell - 2,
                        shown: pose.fill,
                        label: _label.image,
                      )
                    : _LatchPainter(
                        shader: _shader,
                        label: _label.image ?? Glass2.instance?.blank,
                        finish: f,
                        values: [
                          size.width,
                          size.height,
                          pose.fill < .05
                              ? -999
                              : _inset + cell * (.5 + pose.position),
                          size.height / 2,
                          w * pose.fill,
                          h,
                          f.day ? 1 : 0,
                          ...rgb(Glow.of(true, f.day)),
                          ...rgb(Glow.of(true, f.day)),
                          0,
                          0,
                          .25,
                          -1,
                          1,
                          pose.lamp.dx,
                          pose.lamp.dy,
                          pose.power,
                          0,
                          1,
                          1,
                        ],
                      ),
                child: Row(
                  children: [
                    for (final (i, (_, text, _)) in widget.options.indexed)
                      Expanded(
                        child: Semantics(
                          button: true,
                          inMutuallyExclusiveGroup: true,
                          selected: i == _index,
                          label: text,
                          onTap: () => _choose(i),
                          child: SizedBox(height: size.height),
                        ),
                      ),
                  ],
                ),
              );
            },
          ),
        );
      },
    );
  }
}
