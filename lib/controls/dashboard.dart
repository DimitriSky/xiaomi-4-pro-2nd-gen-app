import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../appearance.dart';
import '../charging.dart';
import '../feedback.dart';
import '../readings.dart' show Reading;
import '../scooter.dart';
import 'latch.dart';
import 'look.dart';
import 'mark.dart';
import 'slab.dart';

/// The dashboard shared by finishes with a sliding latch.
class LatchDashboard extends StatefulWidget {
  const LatchDashboard(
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
  State<LatchDashboard> createState() => _LatchDashboardState();
}

class _LatchDashboardState extends State<LatchDashboard> {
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
              bottom: context.finish.skin!.headerPadding,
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
                          : context.finish.skin!.headerIcon(
                              context,
                              Icons.refresh_rounded,
                            ),
                    ),
                    const SizedBox(width: 10),
                  ],
                  SlabIcon(
                    tooltip: 'Settings',
                    onPressed: d.busy
                        ? null
                        : Tactile.button(widget.onSettings),
                    icon: context.finish.skin!.headerIcon(
                      context,
                      Icons.tune_rounded,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        ?context.finish.skin!.headerDivider,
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

  Widget _page(Widget child, {double margin = 20}) => Center(
    heightFactor: 1,
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 480),
      child: Padding(
        padding: EdgeInsets.symmetric(horizontal: margin),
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
              context.finish.floor.withValues(
                alpha: a * context.finish.floor.a,
              ),
          ],
          stops: const [0, .4, 1],
        ),
      ),
      child: CustomPaint(
        painter: context.finish.skin!.footer(context),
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
            margin: context.finish.skin!.latchMargin,
          ),
        ),
      ),
    ),
  );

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
    final noteInset = f.skin!.noteInset;
    final noteStyle = context.finish.lettering(
      13,
      weight: d.chargeReached ? 650 : 450,
      color: d.chargeReached ? f.accent : f.secondary,
    );
    var below = (details ? 78.0 : 0.0) + (d.error == null ? 0 : 92);
    if (note != null) {
      // The charge alert can wrap at larger system font sizes. Reserve the
      // actual lines so the fixed latch doesn't cover the end of the message.
      final text = TextPainter(
        text: TextSpan(text: note, style: noteStyle),
        textScaler: MediaQuery.textScalerOf(context),
        textDirection: Directionality.of(context),
      )..layout(maxWidth: math.max(0, width - 2 * noteInset));
      below += math.max(30, text.height + 14);
      text.dispose();
    }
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
          child: f.skin!.panel(context, d, _drag, width, available - below),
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
            offset: Offset(0, f.skin!.metricsOffset),
            child: _page(
              TweenAnimationBuilder<Color?>(
                tween: ColorTween(end: f.skin!.light(data?.locked)),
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
            child: Padding(
              padding: EdgeInsets.fromLTRB(noteInset, 8, noteInset, 0),
              child: Text(note, textAlign: TextAlign.center, style: noteStyle),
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
        scooterPicture(
          width,
          available - (d.error == null ? 158 : 250),
          scooter: (feather) => f.skin!.welcome(context, d, _drag, feather),
          type: Positioned(
            left: 22,
            top: 26,
            width: 200,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Your phone\nis the key.',
                  style: context.finish.lettering(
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
                  style: context.finish.lettering(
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
    tint: context.finish.skin!.alarm,
    energy: 1.4,
    lamp: const Offset(.05, 20),
    padding: const EdgeInsets.fromLTRB(18, 14, 18, 14),
    child: Semantics(
      liveRegion: true,
      child: SizedBox(
        width: double.infinity,
        child: Text(
          text,
          style: context.finish.lettering(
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
                            style: context.finish.lettering(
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
                            style: context.finish.lettering(
                              12.5,
                              weight: 440,
                              color: f.secondary,
                            ),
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

/// Scale the greeting and scooter in the same coordinate space.
Widget scooterPicture(
  double width,
  double available, {
  required Widget type,
  required Widget Function(bool feather) scooter,
}) {
  const size = stageSize;
  final height = available.clamp(
    300.0,
    math.min(width, 480) * size.height / size.width,
  );
  final feather = height * size.width / size.height < width - 1;
  return SizedBox(
    height: height,
    width: width,
    child: FittedBox(
      child: SizedBox.fromSize(
        size: size,
        child: MediaQuery.withClampedTextScaling(
          maxScaleFactor: 1.12,
          child: Stack(
            clipBehavior: Clip.none,
            children: [type, scooter(feather)],
          ),
        ),
      ),
    ),
  );
}
