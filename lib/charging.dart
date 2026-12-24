import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/services.dart';
import 'package:permission_handler/permission_handler.dart';

import 'feedback.dart';
import 'protocol.dart';

double? scaledFloat(List<int>? raw) {
  if (raw == null || raw.length != 4) return null;
  final n = ByteData.sublistView(bytes(raw)).getFloat32(0, Endian.little) / 100;
  return n.isFinite ? n : null;
}

int? singleByte(List<int>? raw, {int max = 255}) =>
    raw != null && raw.length == 1 && raw.first <= max ? raw.first : null;

class ChargeStats {
  final bool? charging;
  final int? health, cycles;
  final double? voltage, current, watts;

  const ChargeStats({
    this.charging,
    this.health,
    this.cycles,
    this.voltage,
    this.current,
    this.watts,
  });

  factory ChargeStats.decode(Map<Field, List<int>?> values) {
    final volts = scaledFloat(values[Field.voltage]);
    return ChargeStats(
      charging: switch (singleByte(values[Field.charging])) {
        1 => true,
        0 => false,
        _ => null,
      },
      health: singleByte(values[Field.health], max: 100),
      cycles: singleByte(values[Field.cycles]),
      voltage: volts != null && volts >= 0 ? volts : null,
      current: scaledFloat(values[Field.current]),
      watts: scaledFloat(values[Field.power]),
    );
  }
}

/// Missing samples cannot start, end or re-arm a charging session.
class ChargeAlert {
  static const threshold = 90;
  bool reached = false;
  bool observe(bool? charging, int? level) {
    if (charging == false || (level != null && level < threshold)) {
      reached = false;
    }
    if (charging != true || level == null || level < threshold || reached) {
      return false;
    }
    reached = true;
    return true;
  }
}

/// Read-only payload shown on the persistent Android notification / lock screen.
/// Contains no credentials, MAC addresses, or motor-unlock controls.
class WatchNotice {
  final String title;
  final String text;

  /// Connection state: 'connected' | 'reconnecting' | 'searching' | 'outOfRange'.
  final String status;

  /// Motor lock state: true = locked, false = unlocked, null = unknown.
  final bool? locked;
  final bool charging;
  final int? battery;
  final String? rangeLabel;
  final String? timeLeftLabel;
  final String? detail;
  final bool frontWheelLogo;

  const WatchNotice({
    required this.title,
    required this.text,
    this.status = 'connected',
    this.locked,
    this.charging = false,
    this.battery,
    this.rangeLabel,
    this.timeLeftLabel,
    this.detail,
    this.frontWheelLogo = false,
  });

  Map<String, Object?> toMap() => {
    'title': title,
    'text': text,
    'status': status,
    if (locked != null) 'locked': locked,
    'charging': charging,
    if (battery != null) 'battery': battery,
    if (rangeLabel != null) 'range': rangeLabel,
    if (timeLeftLabel != null) 'timeLeft': timeLeftLabel,
    if (detail != null) 'detail': detail,
    'frontWheelLogo': frontWheelLogo,
  };

  @override
  bool operator ==(Object other) =>
      other is WatchNotice &&
      other.title == title &&
      other.text == text &&
      other.status == status &&
      other.locked == locked &&
      other.charging == charging &&
      other.battery == battery &&
      other.rangeLabel == rangeLabel &&
      other.timeLeftLabel == timeLeftLabel &&
      other.detail == detail &&
      other.frontWheelLogo == frontWheelLogo;

  @override
  int get hashCode => Object.hash(
    title,
    text,
    status,
    locked,
    charging,
    battery,
    rangeLabel,
    timeLeftLabel,
    detail,
    frontWheelLogo,
  );

  @override
  String toString() => 'WatchNotice($status | $title | $text)';
}

class ChargeNotifications {
  static const _channel = MethodChannel('scooter/charge');
  bool _asked = false;
  void Function()? _onDisconnect;
  WatchNotice? _pendingNotice;
  bool _pendingPromptPermission = true;

  void attachDisconnectHandler(void Function()? handler) {
    _onDisconnect = handler;
    if (!Platform.isAndroid) return;
    try {
      _channel.setMethodCallHandler((call) async {
        if (call.method == 'onDisconnect') {
          _onDisconnect?.call();
        }
      });
    } catch (_) {
      /* No-op in headless tests without a binding */
    }
  }

  Future<bool> start() async {
    final notice = _pendingNotice;
    final promptPermission = _pendingPromptPermission;
    _pendingNotice = null;
    _pendingPromptPermission = true;
    if (!Platform.isAndroid) return false;
    try {
      if (!await Permission.notification.isGranted) {
        if (!promptPermission || _asked) return false;
        _asked = true;
        if (!await Permission.notification.request().isGranted) return false;
      }
      final args = notice?.toMap();
      return await _channel.invokeMethod<bool>('start', args) ?? false;
    } on PlatformException {
      return false;
    } on MissingPluginException {
      return false;
    }
  }

  Future<bool> startWatch(WatchNotice? notice, {bool promptPermission = true}) {
    _pendingNotice = notice;
    _pendingPromptPermission = promptPermission;
    return start().whenComplete(() {
      if (identical(_pendingNotice, notice)) {
        _pendingNotice = null;
        _pendingPromptPermission = true;
      }
    });
  }

  Future<void> updateWatch(WatchNotice notice) async {
    if (!Platform.isAndroid) return;
    try {
      await _channel.invokeMethod<void>('update', notice.toMap());
    } on PlatformException {
      /* Notification channel may be disabled by user */
    } on MissingPluginException {
      /* No-op in tests */
    }
  }

  Future<void> setSurviveRecents(bool enabled) async {
    if (!Platform.isAndroid) return;
    try {
      await _channel.invokeMethod<void>('setSurviveRecents', enabled);
    } on PlatformException {
      /* No-op */
    } on MissingPluginException {
      /* No-op in tests */
    }
  }

  Future<void> stop() => _send('stop');

  Future<void> alert(int level) async {
    MagneticSound.win.play();
    Pulse.success.play();
    await _send('alert', level);
  }

  Future<void> _send(String action, [int? level]) async {
    if (!Platform.isAndroid) return;
    try {
      await _channel.invokeMethod<void>(action, level);
    } on PlatformException {
      // The dashboard alert also works with system notifications disabled.
    } on MissingPluginException {
      /* No-op in tests */
    }
  }
}
