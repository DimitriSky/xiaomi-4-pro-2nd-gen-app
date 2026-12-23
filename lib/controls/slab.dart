import 'package:flutter/material.dart';

import '../appearance.dart';
import '../glass_motion.dart';
import 'look.dart';

/// The shared surface for cards and buttons. [lamp] is the light's position relative to
/// the slab, in fractions of its width and in logical pixels vertically.
class Slab extends StatelessWidget {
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
  Widget build(BuildContext context) {
    final skin = context.finish.skin!;
    final content = Padding(padding: padding, child: child);
    return GlassMotion(
      builder: (pose) => Transform.scale(
        scale: raised ? 1 - .035 * pose.press : 1,
        child: skin.slab(context, this, pose, content),
      ),
    );
  }
}

/// A round icon button.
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
      tint: f.skin!.light(false),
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
