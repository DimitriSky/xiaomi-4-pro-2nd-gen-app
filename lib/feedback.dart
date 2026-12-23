import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

bool get _mobile =>
    defaultTargetPlatform == TargetPlatform.android ||
    defaultTargetPlatform == TargetPlatform.iOS;

/// Mechanical damped-resonance click sounds modeled after Glass Bench Magnetic.
enum MagneticSound {
  /// Crisp mechanical detent for regular button taps.
  stage('stage'),

  /// Soft low thump when first grabbing a draggable handle.
  touch('touch'),

  /// Sharp metallic detent when crossing the unlock threshold.
  snap('snap'),

  /// Settling thud when a drag cancels and springs back.
  land('land'),

  /// Rising tones reserved for the charge alert.
  win('win'),

  /// Play these after verified motor readback, never on gesture release.
  lock('lock'),
  unlock('unlock'),
  deepLock('deep_lock'),
  deepUnlock('deep_unlock'),
  chimeLock('chime_lock'),
  chimeUnlock('chime_unlock'),
  magnetLock('magnet_lock'),
  magnetUnlock('magnet_unlock'),
  vaultLock('vault_lock'),
  vaultUnlock('vault_unlock'),
  shutterLock('shutter_lock'),
  shutterUnlock('shutter_unlock'),
  airlockLock('airlock_lock'),
  airlockUnlock('airlock_unlock'),
  marimbaLock('marimba_lock'),
  marimbaUnlock('marimba_unlock'),
  dropLock('drop_lock'),
  dropUnlock('drop_unlock'),
  fobLock('fob_lock'),
  fobUnlock('fob_unlock');

  const MagneticSound(this.wireName);
  final String wireName;

  void play() => Tactile.playSound(wireName);
}

enum MotorSound {
  metal('Metal latch', MagneticSound.lock, MagneticSound.unlock),
  deep('Deep clunk', MagneticSound.deepLock, MagneticSound.deepUnlock),
  chime('Glass chime', MagneticSound.chimeLock, MagneticSound.chimeUnlock),
  magnet('Soft magnet', MagneticSound.magnetLock, MagneticSound.magnetUnlock),
  vault('Bank vault', MagneticSound.vaultLock, MagneticSound.vaultUnlock),
  shutter('Shutter', MagneticSound.shutterLock, MagneticSound.shutterUnlock),
  airlock('Airlock', MagneticSound.airlockLock, MagneticSound.airlockUnlock),
  marimba('Marimba', MagneticSound.marimbaLock, MagneticSound.marimbaUnlock),
  drop('Water drop', MagneticSound.dropLock, MagneticSound.dropUnlock),
  fob('Car remote', MagneticSound.fobLock, MagneticSound.fobUnlock);

  /// Settings order: left and right column.
  static const columns = [
    [metal, deep, vault, shutter, airlock],
    [chime, magnet, marimba, drop, fob],
  ];

  const MotorSound(this.label, this.lock, this.unlock);
  final String label;
  final MagneticSound lock, unlock;
}

enum Pulse {
  tick(HapticFeedback.selectionClick),
  tap(HapticFeedback.lightImpact),
  firm(HapticFeedback.mediumImpact),
  stop(HapticFeedback.heavyImpact),
  success(HapticFeedback.successNotification),
  warning(HapticFeedback.warningNotification),
  error(HapticFeedback.errorNotification);

  const Pulse(this._play);
  final Future<void> Function() _play;

  void play() {
    if (_mobile) unawaited(_play());
  }
}

/// Coordinates low-latency native click sounds and haptic feedback.
class Tactile {
  static const _channel = MethodChannel('scooter/feedback');

  static void playSound(String kind, {int? step}) {
    if (!_mobile) return;
    unawaited(_invoke('sound', {'kind': kind, 'step': ?step}));
  }

  static void tick(int step) => playSound('tick', step: step.clamp(0, 20));

  /// Click and tap for controls that report a value instead of a press.
  static void click([Pulse pulse = Pulse.tap]) {
    MagneticSound.stage.play();
    pulse.play();
  }

  /// Wraps a button callback with a crisp magnetic click sound and haptic tap.
  static VoidCallback? button(
    VoidCallback? action, {
    MagneticSound sound = MagneticSound.stage,
    Pulse pulse = Pulse.tap,
  }) => action == null
      ? null
      : () {
          sound.play();
          pulse.play();
          action();
        };

  static Future<void> _invoke(String method, [Object? args]) async {
    try {
      await _channel.invokeMethod<void>(method, args);
    } on MissingPluginException {
      /* Unit tests or unsupported desktop hosts */
    } on PlatformException {
      /* Ignore transient native audio/haptic errors */
    }
  }
}

/// Drives continuous haptic ramp and rising-pitch magnetic drag ticks while
/// sliding the unlock handle, independently of the spring-back animation.
class SlideFeedback {
  static const _channel = MethodChannel('scooter/feedback');
  Timer? _cooldown;
  Timer? _idle;
  bool _armed = false;
  bool _moving = false;
  int _lastSoundStep = -1;

  void start() {
    _lastSoundStep = 0;
    MagneticSound.touch.play();
    Pulse.tap.play();
  }

  void update(double progress, {required bool armed}) {
    if (!_mobile) return;
    final clamped = progress.clamp(0.0, 1.0);
    if (_armed != armed) {
      _armed = armed;
      _silence();
      if (armed) {
        MagneticSound.snap.play();
        Pulse.firm.play();
      } else {
        MagneticSound.land.play();
        Pulse.tick.play();
      }
      _cooldown?.cancel();
      _cooldown = Timer(const Duration(milliseconds: 65), () {});
      return;
    }

    // Play a rising-pitch mechanical tick across 14 detents along the track.
    final soundStep = (clamped * 14).round().clamp(0, 20);
    if (soundStep != _lastSoundStep) {
      _lastSoundStep = soundStep;
      Tactile.tick(soundStep);
    }

    if (_cooldown?.isActive ?? false) return;
    _cooldown = Timer(const Duration(milliseconds: 30), () {});
    _moving = true;
    unawaited(_send('slide', clamped));
    _idle?.cancel();
    _idle = Timer(const Duration(milliseconds: 100), _silence);
  }

  void cancel() {
    reset();
    MagneticSound.land.play();
    Pulse.tick.play();
  }

  void confirmUnlock() {
    reset();
    if (_mobile) unawaited(_send('confirmUnlock'));
  }

  Future<void> _send(String method, [double? value]) async {
    try {
      await _channel.invokeMethod<void>(method, value);
    } on MissingPluginException {
      if (method == 'confirmUnlock') Pulse.success.play();
    } on PlatformException {
      if (method == 'confirmUnlock') Pulse.success.play();
    }
  }

  void _silence() {
    _idle?.cancel();
    if (_moving) unawaited(_send('stop'));
    _moving = false;
  }

  void reset() {
    _silence();
    _cooldown?.cancel();
    _armed = false;
    _lastSoundStep = -1;
  }
}
