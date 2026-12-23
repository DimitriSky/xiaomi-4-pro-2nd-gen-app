import 'package:flutter/material.dart';

import '../appearance.dart';
import '../scooter.dart';
import 'latch.dart';
import 'mark.dart';
import 'slab.dart';

/// Latch settings with a working sample. The sample never reaches the scooter.
class LatchOptions extends StatefulWidget {
  const LatchOptions({
    super.key,
    required this.dashboard,
    required this.wide,
    required this.fill,
    required this.onWide,
    required this.toggle,
  });
  final Dashboard dashboard;
  final bool wide, fill;
  final ValueChanged<bool> onWide;
  final Widget toggle;

  @override
  State<LatchOptions> createState() => _LatchOptionsState();
}

class _LatchOptionsState extends State<LatchOptions> {
  final _drag = ValueNotifier(0.0);
  bool _locked = true;

  @override
  void dispose() {
    _drag.dispose();
    super.dispose();
  }

  void _set(bool locked) {
    final sound = widget.dashboard.preferences.motorSound;
    (locked ? sound.lock : sound.unlock).play();
    setState(() => _locked = locked);
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.dashboard.preferences;
    return Slab(
      padding: const EdgeInsets.fromLTRB(14, 16, 14, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AnimatedSize(
            duration: Duration(
              milliseconds: MediaQuery.disableAnimationsOf(context) ? 0 : 260,
            ),
            curve: Curves.easeOutCubic,
            alignment: Alignment.topCenter,
            child: Latch(
              // A new shape is a new control, so it never morphs mid-slide.
              key: ValueKey(widget.wide),
              locked: _locked,
              busy: false,
              reading: false,
              stage: null,
              succeeded: true,
              preview: true,
              drag: _drag,
              wideHandle: widget.wide,
              fillUnlocked: widget.fill,
              lockLight: p.lockLight,
              unlockLight: p.unlockLight,
              onLock: () => _set(true),
              onUnlock: () => _set(false),
              onReconnect: () {},
            ),
          ),
          const SizedBox(height: 9),
          Text(
            'Try it here. Your scooter stays as it is.',
            textAlign: TextAlign.center,
            style: context.finish.lettering(
              13,
              weight: 440,
              color: context.finish.secondary,
            ),
          ),
          const SizedBox(height: 14),
          Choice(
            options: const [
              (false, 'Round handle', null),
              (true, 'Wide handle', null),
            ],
            value: widget.wide,
            onChanged: widget.onWide,
          ),
          const SizedBox(height: 6),
          widget.toggle,
        ],
      ),
    );
  }
}

/// Logo settings. The wordmark replays whenever its look changes.
class LogoOptions extends StatefulWidget {
  const LogoOptions({
    super.key,
    required this.front,
    required this.motion,
    required this.onFront,
    required this.toggle,
  });
  final bool front, motion;
  final ValueChanged<bool> onFront;
  final Widget toggle;

  @override
  State<LogoOptions> createState() => _LogoOptionsState();
}

class _LogoOptionsState extends State<LogoOptions> {
  int _replay = 0;

  @override
  Widget build(BuildContext context) => Slab(
    padding: const EdgeInsets.fromLTRB(14, 6, 14, 8),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => setState(() => _replay++),
          child: SizedBox(
            height: 82,
            child: Center(
              child: Transform.scale(
                scale: 1.35,
                child: KeyBrand(
                  replay: _replay,
                  front: widget.front,
                  motion: widget.motion,
                ),
              ),
            ),
          ),
        ),
        Choice(
          options: const [
            (false, 'Big rear wheel', null),
            (true, 'Big front wheel', null),
          ],
          value: widget.front,
          onChanged: widget.onFront,
        ),
        const SizedBox(height: 6),
        widget.toggle,
      ],
    ),
  );
}
