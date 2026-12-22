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

class ChargeNotifications {
  static const _channel = MethodChannel('scooter/charge');
  bool _asked = false;

  Future<bool> start() async {
    if (!Platform.isAndroid) return false;
    try {
      if (!await Permission.notification.isGranted) {
        if (_asked) return false;
        _asked = true;
        if (!await Permission.notification.request().isGranted) return false;
      }
      return await _channel.invokeMethod<bool>('start') ?? false;
    } on PlatformException {
      return false;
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
    }
  }
}
