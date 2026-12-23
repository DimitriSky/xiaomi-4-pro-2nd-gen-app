import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../appearance.dart';
import '../charging.dart';
import '../feedback.dart';
import '../readings.dart' show Reading;
import '../scooter.dart';
import '../instrument/panel.dart';
import '../instrument/parts.dart';
import 'latch.dart';
import 'look.dart';
import 'mark.dart';
import 'slab.dart';
import 'stage.dart';

/// The Glass v2 dashboard. Type sits in the open frame between deck and stem,
/// so the scooter and its numbers read as one picture.
class Glass2Dashboard extends StatefulWidget {
  const Glass2Dashboard(
    this.dashboard, {
    super.key,
    required this.replay,
    required this.onSettings,
    required this.onSignIn,
    required this.onAdvanced,
  });
  final Dashboard dashboard;
  final int replay;
  final VoidCallback onSettings, onSignIn, onAdvanced;

  @override
  State<Glass2Dashboard> createState() => _Glass2DashboardState();
}

class _Glass2DashboardState extends State<Glass2Dashboard> {
  final _drag = ValueNotifier(0.0);
  Dashboard get d => widget.dashboard;

  @override
  void dispose() {
    _drag.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final connected = d.paired || d.demo;
    final inset = MediaQuery.viewPaddingOf(context).bottom;
    final bottom = inset + 14;
    return Column(
      children: [
        _page(
          Padding(
            padding: EdgeInsets.only(
              top: 6,
              bottom: context.finish.steel ? 12 : 4,
            ),
            child: MediaQuery.withClampedTextScaling(
              maxScaleFactor: 1.25,
              child: Row(
                children: [
                  Expanded(
                    child: KeyBrand(
                      replay: widget.replay,
                      front: d.preferences.frontWheelLogo,
                      motion: d.preferences.logoMotion,
                    ),
                  ),
                  if (d.demo)
                    TextButton(
                      onPressed: Tactile.button(d.preview),
                      style: TextButton.styleFrom(
                        foregroundColor: context.finish.secondary,
                      ),
                      child: const Text('Exit demo'),
                    ),
                  if (connected) ...[
                    const SizedBox(width: 4),
                    SlabIcon(
                      tooltip: 'Reconnect',
                      onPressed: d.busy ? null : Tactile.button(d.reconnect),
                      icon: d.readingStatus
                          ? SizedBox.square(
                              dimension: 18,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: context.finish.text,
                              ),
                            )
                          : const Icon(Icons.refresh_rounded),
                    ),
                    const SizedBox(width: 10),
                  ],
                  SlabIcon(
                    tooltip: 'Settings',
                    onPressed: d.busy
                        ? null
                        : Tactile.button(widget.onSettings),
                    icon: const Icon(Icons.tune_rounded),
                  ),
                ],
              ),
            ),
          ),
        ),
        if (context.finish.steel) const Seam(),
        Expanded(
          child: LayoutBuilder(
            builder: (context, box) {
              final reserved = connected
                  ? latchHeight(d.preferences.wideLatch) + bottom + 14
                  : inset + 12;
              final available = math.max(0.0, box.maxHeight - reserved);
              return Stack(
                fit: StackFit.expand,
                children: [
                  SingleChildScrollView(
                    padding: EdgeInsets.only(bottom: reserved),
                    child: ConstrainedBox(
                      constraints: BoxConstraints(minHeight: available),
                      child: connected
                          ? _live(context, box.maxWidth, available)
                          : _welcome(context, box.maxWidth, available),
                    ),
                  ),
                  if (connected) _footer(context, bottom),
                ],
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _page(Widget child) => Center(
    heightFactor: 1,
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 480),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20),
        child: child,
      ),
    ),
  );

  Widget _footer(BuildContext context, double bottom) => Align(
    alignment: Alignment.bottomCenter,
    child: DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            for (final a in [0.0, .9, .9])
              context.finish.floor.withValues(alpha: a),
          ],
          stops: const [0, .4, 1],
        ),
      ),
      child: CustomPaint(
        painter: context.finish.steel ? const SteelPlate(shade: false) : null,
        child: Padding(
          padding: EdgeInsets.only(top: 26, bottom: bottom),
          child: _page(
            Latch(
              locked: d.data?.locked,
              busy: d.busy,
              reading: d.readingStatus,
              stage: d.progress,
              succeeded: d.verified || d.demo,
              drag: _drag,
              lockLight: d.preferences.lockLight,
              unlockLight: d.preferences.unlockLight,
              wideHandle: d.preferences.wideLatch,
              fillUnlocked: d.preferences.fillUnlocked,
              onLock: () => d.run(desired: true),
              onUnlock: () => d.run(desired: false),
              onReconnect: d.reconnect,
            ),
          ),
        ),
      ),
    ),
  );

  /// Scales the composition to the space left by [below], never past the page.
  Widget _picture(
    double width,
    double available,
    double below, {
    required Widget type,
    required bool idle,
  }) {
    final height = (available - below).clamp(
      300.0,
      math.min(width, 480) * stageSize.height / stageSize.width,
    );
    final data = d.data;
    final feather = height * stageSize.width / stageSize.height < width - 1;
    return SizedBox(
      height: height,
      width: width,
      child: FittedBox(
        child: SizedBox.fromSize(
          size: stageSize,
          child: MediaQuery.withClampedTextScaling(
            maxScaleFactor: 1.12,
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                type,
                if (context.finish.steel)
                  const Positioned(
                    left: 9,
                    bottom: 34,
                    width: 372,
                    height: 318,
                    child: CustomPaint(painter: SteelScooter()),
                  )
                else
                  Positioned.fill(
                    child: IgnorePointer(
                      child: Stage(
                        locked: data?.locked,
                        battery: data?.battery,
                        charging: d.stats.charging == true,
                        searching: d.busy && d.readingStatus,
                        idle: idle,
                        drag: _drag,
                        feather: feather,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _live(BuildContext context, double width, double available) {
    final f = context.finish;
    final data = d.data;
    final details = d.preferences.showBattery;
    final note = d.chargeReached && data != null
        ? '90% reached. Unplug to stop charging.'
        : d.stats.charging == true &&
              !d.demo &&
              d.preferences.alerts &&
              !d.chargeReached
        ? (d.monitoring
              ? '90% alert active'
              : 'Keep the app open for the 90% alert')
        : null;
    final below =
        (details ? 78.0 : 0.0) +
        (note == null ? 0 : 30) +
        (d.error == null ? 0 : 92);
    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Semantics(
          image: true,
          label: [
            if (data?.battery != null) 'Battery ${data!.battery}%',
            if (d.stats.charging == true) 'Charging',
            if (d.range != null) 'Range ${d.range!.toStringAsFixed(1)} km',
            if (data?.total != null)
              'Odometer ${data!.total!.toStringAsFixed(1)} km',
          ].join(', '),
          child: f.steel
              ? SizedBox(
                  height: math.max(300, available - below),
                  width: math.min(width, 480),
                  child: InstrumentPanel(d, drag: _drag),
                )
              : _picture(
                  width,
                  available,
                  below,
                  idle: false,
                  type: _Readout(d),
                ),
        ),
        if (d.error != null)
          _page(
            Padding(
              padding: const EdgeInsets.only(bottom: 14),
              child: _Notice(d.error!),
            ),
          ),
        if (details)
          // The slab overlaps the lit floor, which gives the frost its color.
          Transform.translate(
            offset: Offset(0, f.steel ? 6 : -10),
            child: _page(
              TweenAnimationBuilder<Color?>(
                tween: ColorTween(end: Glow.of(data?.locked, f.day)),
                duration: const Duration(milliseconds: 700),
                builder: (_, tint, _) => Slab(
                  radius: 26,
                  frosted: true,
                  tint: tint,
                  energy: data?.locked == false ? 1.5 : 1.05,
                  lamp: const Offset(.55, -70),
                  child: Metrics(d.stats),
                ),
              ),
            ),
          ),
        if (note != null)
          Semantics(
            liveRegion: d.chargeReached,
            child: Text(
              note,
              textAlign: TextAlign.center,
              style: mona(
                13,
                weight: d.chargeReached ? 650 : 450,
                color: d.chargeReached ? f.accent : f.secondary,
              ),
            ),
          ),
      ],
    );
  }

  Widget _welcome(BuildContext context, double width, double available) {
    final f = context.finish;
    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        _picture(
          width,
          available,
          d.error == null ? 158 : 250,
          idle: true,
          type: Positioned(
            left: 22,
            top: 26,
            width: 200,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Your phone\nis the key.',
                  style: mona(
                    31,
                    weight: 480,
                    width: 110,
                    height: 1.12,
                    spacing: -.5,
                    color: f.text,
                  ),
                ),
                const SizedBox(height: 14),
                Text(
                  d.busy ? d.progress! : 'Lock and unlock your parked scooter over Bluetooth. Set up once, then use it offline.',
                  style: mona(
                    14,
                    weight: 420,
                    height: 1.45,
                    color: f.secondary,
                  ),
                ),
              ],
            ),
          ),
        ),
        if (d.error != null)
          _page(
            Padding(
              padding: const EdgeInsets.only(bottom: 14),
              child: _Notice(d.error!),
            ),
          ),
        _page(
          SlabAction(
            onPressed: d.busy ? null : Tactile.button(widget.onSignIn),
            icon: Icons.login_rounded,
            label: d.busy ? 'Connecting…' : 'Sign in with Xiaomi',
          ),
        ),
        const SizedBox(height: 10),
        Wrap(
          alignment: WrapAlignment.center,
          spacing: 8,
          children: [
            for (final (label, action) in [
              ('Advanced setup', widget.onAdvanced),
              ('Try demo mode', d.preview),
            ])
              TextButton(
                onPressed: d.busy ? null : Tactile.button(action),
                style: TextButton.styleFrom(foregroundColor: f.secondary),
                child: Text(label),
              ),
          ],
        ),
        const SizedBox(height: 8),
      ],
    );
  }
}

class _Notice extends StatelessWidget {
  const _Notice(this.text);
  final String text;
  @override
  Widget build(BuildContext context) => Slab(
    radius: 22,
    tint: Glow.alarm,
    energy: 1.4,
    lamp: const Offset(.05, 20),
    padding: const EdgeInsets.fromLTRB(18, 14, 18, 14),
    child: Semantics(
      liveRegion: true,
      child: SizedBox(
        width: double.infinity,
        child: Text(
          text,
          style: mona(
            14,
            weight: 480,
            height: 1.4,
            color: context.finish.danger,
          ),
        ),
      ),
    ),
  );
}

/// Status, battery, odometer and range, set in the frame of the scooter.
class _Readout extends StatelessWidget {
  const _Readout(this.d);
  final Dashboard d;

  @override
  Widget build(BuildContext context) {
    final f = context.finish;
    final data = d.data;
    final locked = data?.locked;
    final still = MediaQuery.disableAnimationsOf(context);
    final time = d.updated == null
        ? ''
        : TimeOfDay.fromDateTime(d.updated!).format(context);
    final low = data?.battery != null && data!.battery! <= 15;
    return Stack(
      children: [
        Positioned(
          left: 22,
          top: 20,
          width: 188,
          child: Semantics(
            liveRegion: true,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                TweenAnimationBuilder<double>(
                  key: ValueKey(locked),
                  tween: Tween(begin: 0, end: 1),
                  duration: Duration(milliseconds: still ? 0 : 420),
                  curve: Curves.easeOutCubic,
                  builder: (_, t, _) => FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: Text(
                      locked == null
                          ? (d.busy ? 'Connecting' : 'Unknown')
                          : locked
                          ? 'Locked'
                          : 'Unlocked',
                      maxLines: 1,
                      // The word settles into its width, like a lens focusing.
                      style: mona(
                        37,
                        weight: 520,
                        width: 92 + 20 * t,
                        spacing: -.7,
                        height: 1.15,
                        color: f.text.withValues(alpha: t),
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  d.progress ??
                      (d.demo
                          ? 'Simulated motor'
                          : locked == null
                          ? 'Tap Reconnect'
                          : 'Checked $time'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: mona(13.5, weight: 430, color: f.secondary),
                ),
              ],
            ),
          ),
        ),
        Positioned(
          left: 22,
          top: 146,
          width: 230,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (d.range != null)
                FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.baseline,
                    textBaseline: TextBaseline.alphabetic,
                    children: [
                      Reading(
                        d.range!.toStringAsFixed(1),
                        style: mona(
                          82,
                          weight: 300,
                          width: 100,
                          spacing: -3,
                          height: 1,
                          color: f.text,
                        ),
                      ),
                      const SizedBox(width: 9),
                      Text(
                        'km',
                        style: mona(19, weight: 460, color: f.secondary),
                      ),
                    ],
                  ),
                ),
              const SizedBox(height: 10),
              if (data?.battery != null || data?.total != null)
                Padding(
                  padding: const EdgeInsets.only(left: 3),
                  child: Row(
                    children: [
                      if (d.stats.charging == true) ...[
                        CustomPaint(
                          size: const Size(9, 15),
                          painter: Bolt(f.text),
                        ),
                        const SizedBox(width: 5),
                      ],
                      if (data?.battery != null)
                        Reading(
                          '${data!.battery}%',
                          style: mona(
                            17,
                            weight: 600,
                            color: low ? f.danger : f.text,
                          ),
                        ),
                      const SizedBox(width: 12),
                      if (data?.total != null) Drums(data!.total!),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

/// Five readings on one line. The unit is the label.
class Metrics extends StatelessWidget {
  const Metrics(this.stats, {super.key});
  final ChargeStats stats;

  @override
  Widget build(BuildContext context) {
    final f = context.finish;
    String n(double? v, int digits) =>
        v == null ? '—' : v.toStringAsFixed(digits);
    final cells = [
      (n(stats.voltage, 1), 'volts'),
      (n(stats.current, 2), 'amps'),
      (n(stats.watts, 1), 'watts'),
      (stats.health == null ? '—' : '${stats.health}%', 'health'),
      (stats.cycles?.toString() ?? '—', 'cycles'),
    ];
    // Five columns stay on one line, so cap the type at what the slab can hold.
    return MediaQuery.withClampedTextScaling(
      maxScaleFactor: 1.2,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 15),
        child: Row(
          children: [
            for (final (value, unit) in cells)
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 3),
                  child: MergeSemantics(
                    child: Column(
                      children: [
                        FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Reading(
                            value,
                            style: mona(
                              18,
                              weight: 520,
                              width: 100,
                              color: f.text,
                            ),
                          ),
                        ),
                        const SizedBox(height: 2),
                        FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(
                            unit,
                            style: mona(12.5, weight: 440, color: f.secondary),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
