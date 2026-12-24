import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:permission_handler/permission_handler.dart';

import 'appearance.dart';
import 'feedback.dart';
import 'glass.dart';
import 'glass_motion.dart';
import 'controls/picker.dart';
import 'controls/dashboard.dart';
import 'controls/options.dart';
import 'readings.dart';
import 'scooter.dart';
import 'surfaces.dart';

class DashboardSettings extends StatefulWidget {
  final Dashboard dashboard;
  final VoidCallback onKeySettings;
  const DashboardSettings(
    this.dashboard, {
    super.key,
    required this.onKeySettings,
  });

  @override
  State<DashboardSettings> createState() => _DashboardSettingsState();
}

class _DashboardSettingsState extends State<DashboardSettings> {
  late final initial = widget.dashboard.preferences;
  late double divider = initial.divider;
  late Finish finish = initial.finish;
  late MotorSound sound = initial.motorSound;
  late bool glass = initial.glass,
      alerts = initial.alerts,
      stayConnectedWhenLocked = initial.stayConnectedWhenLocked,
      autoConnectInBackground = initial.autoConnectInBackground,
      surviveRecents = initial.surviveRecents,
      lockLight = initial.lockLight,
      unlockLight = initial.unlockLight,
      showBattery = initial.showBattery,
      wideLatch = initial.wideLatch,
      fillUnlocked = initial.fillUnlocked,
      frontWheelLogo = initial.frontWheelLogo,
      logoMotion = initial.logoMotion;
  late int lockKeepAliveMinutes = initial.lockKeepAliveMinutes;
  late int autoConnectMinutes = initial.autoConnectMinutes;
  int revision = 0;
  int _iconRevision = 0;

  @override
  void initState() {
    super.initState();
    unawaited(widget.dashboard.refreshAppIcon());
  }

  Future<void> _selectAppIcon(bool front, {required bool feedback}) async {
    final d = widget.dashboard;
    if (feedback) {
      if (d.frontWheelIcon == front && !d.switchingAppIcon) return;
      Pulse.tick.play();
      MagneticSound.stage.play();
    }
    final current = ++_iconRevision;
    final messenger = ScaffoldMessenger.of(context);
    try {
      await d.selectAppIcon(front);
    } catch (e) {
      if (current == _iconRevision && messenger.mounted) {
        final message = switch (e) {
          PlatformException(:final code) when code == 'unsupported' =>
            'Alternate app icons are not supported on this device.',
          _ => 'Could not change the app icon. Try again.',
        };
        messenger
          ..hideCurrentSnackBar()
          ..showSnackBar(SnackBar(content: Text(message)));
      }
    }
  }

  /// Applies and saves an edit. [sound] replaces the click when the control
  /// has a sound of its own.
  Future<void> change(
    VoidCallback edit, {
    MagneticSound? Function()? sound,
  }) async {
    Pulse.tick.play();
    setState(edit);
    (sound?.call() ?? MagneticSound.stage).play();
    final current = ++revision;
    final messenger = ScaffoldMessenger.of(context);
    try {
      await widget.dashboard.savePreferences(
        Preferences(
          finish: finish,
          motorSound: this.sound,
          divider: divider,
          glass: glass,
          alerts: alerts,
          stayConnectedWhenLocked: stayConnectedWhenLocked,
          lockKeepAliveMinutes: lockKeepAliveMinutes,
          autoConnectInBackground: autoConnectInBackground,
          autoConnectMinutes: autoConnectMinutes,
          surviveRecents: surviveRecents,
          showBattery: showBattery,
          lockLight: lockLight,
          unlockLight: unlockLight,
          wideLatch: wideLatch,
          fillUnlocked: fillUnlocked,
          frontWheelLogo: frontWheelLogo,
          logoMotion: logoMotion,
        ),
      );
    } catch (_) {
      if (current == revision && mounted) {
        setState(() => finish = widget.dashboard.preferences.finish);
      }
      if (current == revision && messenger.mounted) {
        messenger.showSnackBar(
          const SnackBar(
            content: Text(
              'Could not save settings. Unlock your phone and try again.',
            ),
          ),
        );
      }
    }
  }

  Widget _durationPicker(
    BuildContext context, {
    required String label,
    required int selectedMinutes,
    required ValueChanged<int> onSelect,
    required String caption,
  }) => Padding(
    padding: const EdgeInsets.only(top: 12, bottom: 8),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(label, style: Theme.of(context).textTheme.bodyLarge),
            ),
            Text(
              Preferences.formatKeepAlive(selectedMinutes),
              style: TextStyle(
                color: context.finish.accent,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final mins in Preferences.keepAliveChoices)
              ChoiceChip(
                label: Text(Preferences.formatKeepAlive(mins)),
                selected: selectedMinutes == mins,
                backgroundColor: Colors.transparent,
                selectedColor: context.finish.accent.withValues(alpha: 0.2),
                checkmarkColor: context.finish.accent,
                side: BorderSide(
                  color: selectedMinutes == mins
                      ? context.finish.accent
                      : context.finish.rule,
                ),
                labelStyle: TextStyle(
                  color: selectedMinutes == mins
                      ? context.finish.accent
                      : context.finish.text,
                  fontWeight: selectedMinutes == mins
                      ? FontWeight.w700
                      : FontWeight.w500,
                ),
                onSelected: (_) {
                  if (selectedMinutes != mins) onSelect(mins);
                },
              ),
          ],
        ),
        const SizedBox(height: 6),
        Text(
          caption,
          style: TextStyle(color: context.finish.secondary, fontSize: 12),
        ),
      ],
    ),
  );

  Widget group(List<Widget> children) {
    final content = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: children,
    );
    return context.finish.glass
        ? SurfacePanel(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            child: content,
          )
        : content;
  }

  Widget section(String text) => Padding(
    padding: const EdgeInsets.fromLTRB(4, 20, 4, 10),
    child: Text(
      text,
      style: context.finish.v2
          ? context.finish.lettering(
              15,
              weight: 580,
              width: 112,
              color: context.finish.text,
            )
          : TextStyle(
              color: context.finish.accent,
              fontSize: 16,
              fontWeight: FontWeight.w700,
            ),
    ),
  );

  Widget toggle(
    String title,
    bool value,
    ValueChanged<bool> update, {
    String? hint,
    Color? color,
    bool enabled = true,
  }) {
    void select(bool next) => change(() => update(next));
    final f = context.finish;
    if (!f.glass) {
      return SwitchListTile.adaptive(
        contentPadding: EdgeInsets.zero,
        title: Text(title),
        subtitle: hint == null ? null : Text(hint),
        value: value,
        activeTrackColor: color,
        onChanged: enabled ? select : null,
      );
    }
    return MergeSemantics(
      child: Semantics(
        toggled: value,
        enabled: enabled,
        child: ListTile(
          enabled: enabled,
          contentPadding: EdgeInsets.zero,
          title: Text(title),
          subtitle: hint == null
              ? null
              : Text(hint, style: TextStyle(color: f.secondary)),
          onTap: enabled ? () => select(!value) : null,
          trailing: Opacity(
            opacity: enabled ? 1 : .38,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              excludeFromSemantics: true,
              onHorizontalDragEnd: enabled
                  ? (details) {
                      final dx = details.primaryVelocity ?? 0;
                      final next = dx == 0 ? !value : dx > 0;
                      if (next != value) select(next);
                    }
                  : null,
              child: SizedBox(
                height: 48,
                width: 56,
                child: Center(
                  child: f.v2
                      ? Rocker(value: value, tint: color)
                      : _SwitchTrack(
                          value: value,
                          tint:
                              color ??
                              (f.day ? const Color(0xff75ad31) : f.accent),
                        ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final d = widget.dashboard;
    final v2 = context.finish.v2;
    return AppScaffold(
      title: 'Settings',
      body: SafeArea(
        bottom: false,
        left: false,
        right: false,
        child: LayoutBuilder(
          builder: (context, box) {
            final safe = MediaQuery.paddingOf(context);
            // The settings column stays centered. Only the theme strip can
            // scroll across its margins, all the way to the screen edges.
            final gutter = math.max(
              20.0,
              (box.maxWidth - safe.horizontal - 480) / 2,
            );
            final inset = EdgeInsets.only(
              left: safe.left + gutter,
              right: safe.right + gutter,
            );
            Iterable<Widget> padded(List<Widget> items) =>
                items.map((child) => Padding(padding: inset, child: child));

            return ListView(
              padding: EdgeInsets.only(top: 10, bottom: safe.bottom + 24),
              children: [
                ...padded([
                  ListenableBuilder(
                    listenable: d,
                    builder: (_, _) => _RangeStepper(
                      divider: divider,
                      raw: d.data?.range,
                      onChanged: (v) => change(() => divider = v),
                    ),
                  ),
                  section('Appearance'),
                ]),
                if (v2)
                  ThemePicker(
                    inset: inset,
                    value: finish,
                    onChanged: (v) => change(() => finish = v),
                  )
                else
                  ThemeStrip(
                    inset: inset,
                    minWidth: 10 + 84.0 * _ThemeSelector._options.length,
                    child: _ThemeSelector(
                      value: finish,
                      onChanged: (v) => change(() => finish = v),
                    ),
                  ),
                ...padded([
                  const SizedBox(height: 12),
                  group([
                    if (!v2) toggle('Glass controls', glass, (v) => glass = v),
                    if (context.finish.skin?.hasRestingLight ?? true) ...[
                      toggle(
                        v2 ? 'Light on Lock' : 'Blue light on Lock',
                        lockLight,
                        (v) => lockLight = v,
                        color: v2 ? context.finish.skin!.light(true) : lockBlue,
                        enabled: glass || v2,
                      ),
                      toggle(
                        v2 ? 'Light on Unlock' : 'Green light on Unlock',
                        unlockLight,
                        (v) => unlockLight = v,
                        color: v2
                            ? context.finish.skin!.light(false)
                            : unlockGreen,
                        enabled: glass || v2,
                      ),
                      Divider(height: 1, color: context.finish.rule),
                    ],
                    toggle(
                      'Show battery details on dashboard',
                      showBattery,
                      (v) => showBattery = v,
                    ),
                  ]),
                  const SizedBox(height: 14),
                  ListenableBuilder(
                    listenable: d,
                    builder: (_, _) => v2
                        ? SurfacePanel(child: Metrics(d.stats))
                        : BatteryDetails(d.stats),
                  ),
                  if (v2) ...[
                    section('Motor control'),
                    LatchOptions(
                      dashboard: d,
                      wide: wideLatch,
                      fill: fillUnlocked,
                      onWide: (v) => change(() => wideLatch = v),
                      toggle: toggle(
                        'Full-width Lock button',
                        fillUnlocked,
                        (v) => fillUnlocked = v,
                        hint: 'Fills the bar while unlocked, then shrinks into the handle as it locks.',
                      ),
                    ),
                    section('Logo'),
                    LogoOptions(
                      front: frontWheelLogo,
                      motion: logoMotion,
                      onFront: (v) {
                        unawaited(change(() => frontWheelLogo = v));
                        unawaited(_selectAppIcon(v, feedback: false));
                      },
                      toggle: toggle(
                        'Animated letters',
                        logoMotion,
                        (v) => logoMotion = v,
                      ),
                    ),
                    section('App icon'),
                  ],
                ]),
                if (v2)
                  ListenableBuilder(
                    listenable: d,
                    builder: (_, _) => AppIconPicker(
                      inset: inset,
                      front: d.frontWheelIcon,
                      onChanged: (v) =>
                          unawaited(_selectAppIcon(v, feedback: true)),
                    ),
                  ),
                ...padded([
                  section('Motor sounds'),
                  group([
                    // Two columns. Choosing a sound plays it.
                    for (
                      var row = 0;
                      row < MotorSound.columns.first.length;
                      row++
                    )
                      Row(
                        children: [
                          for (final column in MotorSound.columns)
                            Expanded(
                              child: _SoundOption(
                                option: column[row],
                                value: sound,
                                onChanged: (v) => change(
                                  () => sound = v,
                                  sound: () => v.lock,
                                ),
                              ),
                            ),
                        ],
                      ),
                    Divider(height: 1, color: context.finish.rule),
                    Row(
                      children: [
                        for (final lock in [true, false])
                          Expanded(
                            child: TextButton.icon(
                              onPressed: () {
                                Pulse.tap.play();
                                (lock ? sound.lock : sound.unlock).play();
                              },
                              icon: const Icon(
                                Icons.play_arrow_rounded,
                                size: 18,
                              ),
                              label: Text(
                                lock ? 'Play lock' : 'Play unlock',
                                textAlign: TextAlign.center,
                              ),
                            ),
                          ),
                      ],
                    ),
                  ]),
                  section('Notifications'),
                  group([
                    toggle(
                      '90% charge alert',
                      alerts,
                      (v) => alerts = v,
                      hint: Platform.isAndroid
                          ? 'Stays connected and auto-reconnects while charging below 90%. Allow notifications for screen-off alerts.'
                          : 'Keep ScooterKey open and stay in Bluetooth range while charging.',
                    ),
                    if (Platform.isAndroid &&
                        (alerts ||
                            stayConnectedWhenLocked ||
                            autoConnectInBackground))
                      TextButton(
                        onPressed: Tactile.button(openAppSettings),
                        child: const Text('Notification permissions'),
                      ),
                  ]),
                  section('Background connection'),
                  group([
                    toggle(
                      'Auto-connect in background',
                      autoConnectInBackground,
                      (v) => autoConnectInBackground = v,
                      hint: Platform.isAndroid
                          ? 'Searches when you open ScooterKey or unlock the motor, and keeps Bluetooth ready in the background until the limit expires.'
                          : 'Keeps the Bluetooth session warm after opening or unlocking (Android background service required for screen-off auto-connect).',
                    ),
                    if (autoConnectInBackground) ...[
                      Divider(height: 1, color: context.finish.rule),
                      _durationPicker(
                        context,
                        label: 'Auto-connect limit',
                        selectedMinutes: autoConnectMinutes,
                        onSelect: (mins) =>
                            change(() => autoConnectMinutes = mins),
                        caption: 'Counts from opening ScooterKey or unlocking. Stops automatically once charging finishes.',
                      ),
                    ],
                    Divider(height: 1, color: context.finish.rule),
                    toggle(
                      'Stay connected when locked',
                      stayConnectedWhenLocked,
                      (v) => stayConnectedWhenLocked = v,
                      hint: Platform.isAndroid
                          ? 'Keeps Bluetooth ready while parked, shows lock status on the lock screen, and reconnects when you return.'
                          : 'Keeps the Bluetooth session warm while parked (Android background service required for screen-off reconnect).',
                    ),
                    if (stayConnectedWhenLocked) ...[
                      Divider(height: 1, color: context.finish.rule),
                      _durationPicker(
                        context,
                        label: 'Time limit',
                        selectedMinutes: lockKeepAliveMinutes,
                        onSelect: (mins) =>
                            change(() => lockKeepAliveMinutes = mins),
                        caption: 'Stops automatically after the limit (max 3h) or when you tap Disconnect below.',
                      ),
                    ],
                    if (Platform.isAndroid) ...[
                      Divider(height: 1, color: context.finish.rule),
                      toggle(
                        'Keep running after swiping from Recents',
                        surviveRecents,
                        (v) => surviveRecents = v,
                        hint: 'Keeps the background connection and status notification alive if you swipe ScooterKey away from Recents.',
                      ),
                    ],
                    if (!d.demo)
                      ListenableBuilder(
                        listenable: d,
                        builder: (context, _) {
                          final active = d.canDisconnect;
                          return Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Divider(height: 1, color: context.finish.rule),
                              TextButton.icon(
                                onPressed: active
                                    ? Tactile.button(() {
                                        d.disconnect();
                                      })
                                    : null,
                                icon: const Icon(
                                  Icons.bluetooth_disabled_rounded,
                                  size: 18,
                                ),
                                label: Text(
                                  active ? 'Disconnect' : 'Not connected',
                                ),
                              ),
                            ],
                          );
                        },
                      ),
                  ]),
                  if (!d.demo) ...[
                    const SizedBox(height: 16),
                    group([
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        leading: const Icon(Icons.key_rounded),
                        title: const Text('Key settings'),
                        trailing: const Icon(Icons.chevron_right_rounded),
                        onTap: Tactile.button(widget.onKeySettings),
                      ),
                    ]),
                  ],
                ]),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _SoundOption extends StatelessWidget {
  const _SoundOption({
    required this.option,
    required this.value,
    required this.onChanged,
  });
  final MotorSound option, value;
  final ValueChanged<MotorSound> onChanged;

  @override
  Widget build(BuildContext context) {
    final f = context.finish;
    final chosen = option == value;
    return Semantics(
      inMutuallyExclusiveGroup: true,
      checked: chosen,
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: () => onChanged(option),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 56),
          child: Row(
            children: [
              Icon(
                chosen
                    ? Icons.radio_button_checked_rounded
                    : Icons.radio_button_off_rounded,
                color: chosen ? f.accent : f.secondary,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  option.label,
                  style: Theme.of(context).textTheme.bodyLarge
                      ?.copyWith(color: chosen ? f.accent : f.text),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _RangeStepper extends StatelessWidget {
  const _RangeStepper({
    required this.divider,
    required this.raw,
    required this.onChanged,
  });
  final double divider;
  final double? raw;
  final ValueChanged<double> onChanged;
  @override
  Widget build(BuildContext context) {
    final f = context.finish;
    final label = divider.toString();
    // Snap a legacy custom value onto the nearest tenth in the chosen direction.
    final scaled = divider * 10;
    final lower = scaled.isFinite ? (scaled.ceilToDouble() - 1) / 10 : divider;
    final higher = scaled.isFinite
        ? (scaled.floorToDouble() + 1) / 10
        : divider;
    return SurfacePanel(
      padding: const EdgeInsets.fromLTRB(16, 6, 16, 16),
      child: Column(
        children: [
          Row(
            children: [
              const Expanded(
                child: Text(
                  'Range divider',
                  style: TextStyle(fontWeight: FontWeight.w600, fontSize: 17),
                ),
              ),
              TextButton(
                onPressed: divider == 2 ? null : () => onChanged(2),
                child: const Text('Reset'),
              ),
            ],
          ),
          Row(
            children: [
              SurfaceIcon(
                tooltip: 'Decrease divider',
                icon: const Icon(Icons.remove_rounded),
                tonal: true,
                onPressed: lower <= 0 || lower >= divider
                    ? null
                    : () => onChanged(lower),
              ),
              Expanded(
                child: Column(
                  children: [
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        '÷ $label',
                        style: TextStyle(
                          color: f.text,
                          fontSize: 28,
                          fontWeight: f.v2 ? FontWeight.w400 : FontWeight.w700,
                          fontFeatures: [
                            if (!f.v2) const FontFeature.tabularFigures(),
                          ],
                        ),
                      ),
                    ),
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      child: DefaultTextStyle(
                        style: TextStyle(
                          fontFamily:
                              f.skin?.controlsFont ??
                              (f.v2 ? 'Mona Sans' : 'Roboto'),
                          color: f.secondary,
                          fontSize: 14,
                        ),
                        child: raw == null
                            ? const Text('Default 2.0')
                            : Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(raw!.toStringAsFixed(1)),
                                  Padding(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 6,
                                    ),
                                    child: Icon(
                                      Icons.arrow_forward_rounded,
                                      size: 15,
                                      color: f.secondary,
                                    ),
                                  ),
                                  Text(
                                    '${(raw! / divider).toStringAsFixed(1)} km',
                                  ),
                                ],
                              ),
                      ),
                    ),
                  ],
                ),
              ),
              SurfaceIcon(
                tooltip: 'Increase divider',
                icon: const Icon(Icons.add_rounded),
                tonal: true,
                onPressed: higher <= divider ? null : () => onChanged(higher),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _ThemeSelector extends StatelessWidget {
  const _ThemeSelector({required this.value, required this.onChanged});
  final Finish value;
  final ValueChanged<Finish> onChanged;
  static final _options = Finish.legacyOptions;
  @override
  Widget build(BuildContext context) {
    final f = context.finish;
    return LayoutBuilder(
      builder: (_, box) {
        final w = (box.maxWidth - 10) / _options.length;
        return GlassMotion(
          position: _options.indexOf(value).toDouble(),
          builder: (pose) {
            final x = 5 + w * pose.position;
            return CustomPaint(
              painter: GlassBed(pose: pose, day: f.day, ribbed: true),
              child: SizedBox(
                height: 74,
                child: Stack(
                  children: [
                    Positioned(
                      top: 5,
                      bottom: 5,
                      left: x,
                      width: w,
                      child: CustomPaint(
                        painter: GlassLens(
                          pose: pose,
                          origin: Offset(x, 5),
                          day: f.day,
                          fluted: false,
                        ),
                      ),
                    ),
                    Positioned.fill(
                      left: 5,
                      right: 5,
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          for (final option in _options)
                            Expanded(
                              child: Semantics(
                                selected: option == value,
                                child: TextButton(
                                  style: TextButton.styleFrom(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 5,
                                    ),
                                    foregroundColor: option == value
                                        ? f.text
                                        : f.secondary,
                                  ),
                                  onPressed: () => onChanged(option),
                                  child: Column(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Icon(option.icon, size: 20),
                                      const SizedBox(height: 3),
                                      FittedBox(
                                        fit: BoxFit.scaleDown,
                                        child: Text(
                                          option.label,
                                          style: const TextStyle(
                                            fontSize: 13,
                                            fontWeight: FontWeight.w700,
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
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }
}

class _SwitchTrack extends StatelessWidget {
  const _SwitchTrack({required this.value, required this.tint});
  final bool value;
  final Color tint;
  @override
  Widget build(BuildContext context) {
    final day = context.finish.day;
    return GlassMotion(
      position: value ? 1 : 0,
      builder: (pose) {
        final x = 3 + 24 * pose.position;
        final level = pose.position.clamp(0.0, 1.0);
        return CustomPaint(
          painter: GlassBed(pose: pose, day: day),
          child: SizedBox(
            width: 56,
            height: 32,
            child: Stack(
              children: [
                Positioned.fill(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(16),
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [
                          tint.withValues(alpha: .41 * level),
                          tint.withValues(alpha: .95 * level),
                        ],
                      ),
                    ),
                  ),
                ),
                Positioned(
                  left: x,
                  top: 3,
                  width: 26,
                  height: 26,
                  child: CustomPaint(
                    painter: GlassLens(
                      day: day,
                      pose: pose,
                      fluted: false,
                      origin: Offset(x, 3),
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}
