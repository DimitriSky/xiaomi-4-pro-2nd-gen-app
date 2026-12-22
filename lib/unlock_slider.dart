import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

import 'art.dart';
import 'feedback.dart';
import 'glass.dart';

/// Slide-to-unlock control modeled after WalkSlider, paired with magnetic
/// mechanical click/drag audio and continuous haptic ramp.
class UnlockSlider extends StatefulWidget {
  const UnlockSlider({
    super.key,
    required this.onConfirm,
    this.busy = false,
    this.glass = false,
  });

  final VoidCallback? onConfirm;
  final bool busy, glass;

  @override
  State<UnlockSlider> createState() => _UnlockSliderState();
}

class _UnlockSliderState extends State<UnlockSlider>
    with SingleTickerProviderStateMixin {
  static const _height = 64.0;
  static const _inset = 4.0;
  static const _threshold = 0.7;

  late final _progress = AnimationController(vsync: this);
  final _feedback = SlideFeedback();
  double? _origin;

  @override
  void dispose() {
    _feedback.reset();
    _progress.dispose();
    super.dispose();
  }

  @override
  void didUpdateWidget(UnlockSlider oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.onConfirm == null || oldWidget.busy != widget.busy) {
      _feedback.reset();
      _origin = null;
      _progress.reset();
    }
  }

  void _cancel() {
    if (_origin == null) return;
    _feedback.cancel();
    _origin = null;
    _progress.animateBack(
      0,
      duration: const Duration(milliseconds: 260),
      curve: Curves.easeOutBack,
    );
  }

  void _release(DragEndDetails details) {
    if (_origin == null) return;
    if (_progress.value < _threshold) {
      _cancel();
      return;
    }
    _origin = null;
    _progress.reset();
    _confirm();
  }

  void _confirm() {
    _feedback.confirmUnlock();
    widget.onConfirm?.call();
  }

  void _start(DragStartDetails details) {
    if (_progress.isAnimating) return;
    _origin = details.globalPosition.dx;
    _feedback.start();
  }

  Widget _handle(double travel) {
    final disabled = widget.onConfirm == null || widget.busy;
    return MouseRegion(
      cursor: disabled
          ? SystemMouseCursors.basic
          : _origin == null
          ? SystemMouseCursors.grab
          : SystemMouseCursors.grabbing,
      child: Listener(
        onPointerCancel: (_) => _cancel(),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          dragStartBehavior: DragStartBehavior.down,
          onHorizontalDragStart: disabled ? null : _start,
          onHorizontalDragUpdate: disabled
              ? null
              : (details) {
                  if (_origin == null || travel <= 0) return;
                  final value =
                      ((details.globalPosition.dx - _origin!) / travel).clamp(
                        0.0,
                        1.0,
                      );
                  if (value == _progress.value) return;
                  _progress.value = value;
                  _feedback.update(value, armed: value >= _threshold);
                },
          onHorizontalDragEnd: disabled ? null : _release,
          onHorizontalDragCancel: disabled ? null : _cancel,
          child: widget.glass
              ? AnimatedScale(
                  duration: const Duration(milliseconds: 100),
                  scale: _origin == null ? 1 : 1.06,
                  child: CustomPaint(
                    painter: const GlassLens(slider: true),
                    child: Center(
                      child: widget.busy
                          ? const SizedBox.square(
                              dimension: 24,
                              child: CircularProgressIndicator(
                                strokeWidth: 2.5,
                                color: glassInk,
                              ),
                            )
                          : Icon(
                              _progress.value >= _threshold
                                  ? Icons.lock_open_rounded
                                  : Icons.lock_rounded,
                              size: 32,
                              color: glassInk,
                            ),
                    ),
                  ),
                )
              : DecoratedBox(
                  decoration: BoxDecoration(
                    color: ink,
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Center(
                    child: widget.busy
                        ? const SizedBox.square(
                            dimension: 22,
                            child: CircularProgressIndicator(
                              color: lime,
                              strokeWidth: 2.5,
                            ),
                          )
                        : const Icon(
                            Icons.lock_open_rounded,
                            size: 26,
                            color: lime,
                          ),
                  ),
                ),
        ),
      ),
    );
  }

  Widget _glassTrack(String label) => SizedBox(
    height: 96,
    child: CustomPaint(
      painter: const GlassBed(ribbed: true),
      child: LayoutBuilder(
        builder: (_, constraints) {
          final width = constraints.maxWidth;
          final travel = width / 2 - 8;
          return AnimatedBuilder(
            animation: _progress,
            builder: (_, _) {
              final t = widget.busy ? 1.0 : _progress.value;
              return Stack(
                alignment: Alignment.center,
                children: [
                  Positioned(
                    left: widget.busy ? 0 : width / 2,
                    width: width / 2,
                    child: Opacity(
                      opacity: widget.busy ? 1 : (1 - t * 2).clamp(0, 1),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(
                            Icons.lock_open_rounded,
                            color: Color(0xffaaa7a2),
                            size: 27,
                          ),
                          const SizedBox(height: 4),
                          Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 10),
                            child: FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Text(
                                label,
                                style: const TextStyle(
                                  color: glassInk,
                                  fontSize: 15,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  Positioned(
                    left: 8 + travel * t,
                    width: width / 2 - 8,
                    top: 8,
                    bottom: 8,
                    child: _handle(travel),
                  ),
                ],
              );
            },
          );
        },
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final disabled = widget.onConfirm == null || widget.busy;
    final label = widget.busy ? 'Unlocking…' : 'Slide to unlock';

    return Semantics(
      button: true,
      enabled: !disabled,
      label: 'Unlock motor',
      onTap: disabled ? null : _confirm,
      excludeSemantics: true,
      child: widget.glass
          ? _glassTrack(label)
          : Container(
              height: _height,
              width: double.infinity,
              decoration: BoxDecoration(
                color: lime,
                borderRadius: BorderRadius.circular(24),
              ),
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final travel = (constraints.maxWidth - _height).clamp(
                    0.0,
                    double.infinity,
                  );
                  return AnimatedBuilder(
                    animation: _progress,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: _height),
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                          label,
                          style: const TextStyle(
                            fontFamily: 'Roboto',
                            fontSize: 18,
                            fontWeight: FontWeight.w700,
                            color: ink,
                          ),
                        ),
                      ),
                    ),
                    builder: (context, text) {
                      final progress = widget.busy ? 1.0 : _progress.value;
                      return Stack(
                        alignment: Alignment.center,
                        children: [
                          Opacity(
                            opacity: widget.busy
                                ? 1.0
                                : (1 - progress * 2.4).clamp(0.0, 1.0),
                            child: text,
                          ),
                          if (!disabled)
                            Positioned(
                              right: 18,
                              child: Opacity(
                                opacity: (1 - progress * 2.0).clamp(0.0, 1.0),
                                child: const Icon(
                                  Icons.keyboard_double_arrow_right_rounded,
                                  size: 24,
                                  color: Colors.black54,
                                ),
                              ),
                            ),
                          Positioned(
                            left: _inset + travel * progress,
                            top: _inset,
                            bottom: _inset,
                            width: _height - 2 * _inset,
                            child: _handle(travel),
                          ),
                        ],
                      );
                    },
                  );
                },
              ),
            ),
    );
  }
}
