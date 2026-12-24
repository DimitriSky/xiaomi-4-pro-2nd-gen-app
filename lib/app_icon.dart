import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Reads and switches the launcher icon registered with the operating system.
/// The active icon is queried directly from Android `PackageManager` or iOS
/// `UIApplication.alternateIconName`, never stored in `Preferences`.
class AppIcon {
  static const _channel = MethodChannel('scooter/icon');
  bool _fallbackFront = false;

  bool get _mobile =>
      defaultTargetPlatform == TargetPlatform.android ||
      defaultTargetPlatform == TargetPlatform.iOS;

  /// Returns `true` when the front-wheel launcher icon is currently active.
  Future<bool> current() async {
    if (!_mobile) return _fallbackFront;
    try {
      final active = await _channel.invokeMethod<bool>('get');
      if (active != null) _fallbackFront = active;
      return active ?? _fallbackFront;
    } on MissingPluginException {
      return _fallbackFront;
    }
  }

  /// Switches the launcher icon to [front] if it is not already active.
  Future<bool> select(bool front) async {
    if (!_mobile) {
      _fallbackFront = front;
      return front;
    }
    try {
      final active = await _channel.invokeMethod<bool>('get');
      if (active == front) {
        _fallbackFront = front;
        return front;
      }
      final updated = await _channel.invokeMethod<bool>('set', front);
      _fallbackFront = updated ?? front;
      return _fallbackFront;
    } on MissingPluginException {
      _fallbackFront = front;
      return front;
    }
  }
}
