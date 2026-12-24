import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import 'app_icon.dart';
import 'appearance.dart';
import 'controls/skin.dart';
import 'glass.dart' show loadGlass;
import 'bluetooth.dart';
import 'feedback.dart';
import 'protocol.dart';
import 'charging.dart';

class Profile {
  final String id;
  final OwnerKey key;
  final String? mac;
  final String? name;

  const Profile(this.id, this.key, {this.mac, this.name});

  @override
  String toString() => 'Profile(hasId=${id.isNotEmpty}, redacted)';
}

class Vault {
  static const _store = FlutterSecureStorage(
    iOptions: IOSOptions(
      accessibility: KeychainAccessibility.unlocked_this_device,
    ),
  );
  static const _entry = 'scooter.owner.v1';

  static Profile decodeProfile(String raw) {
    final Object? parsed;
    try {
      parsed = jsonDecode(raw);
    } on FormatException {
      throw const Trouble('Please set up your key again.');
    }
    if (parsed is! Map) {
      throw const Trouble('Please set up your key again.');
    }
    final keyHex = parsed['key'];
    final pin = parsed['pin']?.toString() ?? '';
    final id = parsed['id']?.toString() ?? '';
    if (keyHex is! String || id.isEmpty) {
      throw const Trouble('Please set up your key again.');
    }
    // Legacy v0.1.0 profiles stored {id, key, pin} without encrypt_type and
    // always represented passcode-encrypted (encrypt_type == 1) keys.
    final KeyFormat? format = parsed.containsKey('encrypt_type')
        ? KeyFormat.fromEncryptType(parsed['encrypt_type'])
        : KeyFormat.pinEncrypted;
    if (format == null) {
      throw const Trouble('Please set up your key again.');
    }
    final key = OwnerKey(keyHex, pin, format: format);
    if (!key.valid) {
      throw const Trouble('Please set up your key again.');
    }
    final mac = normalizeMac(parsed['mac']?.toString()) ?? normalizeMac(id);
    final rawName = parsed['name']?.toString().trim();
    return Profile(
      id,
      key,
      mac: mac,
      name: (rawName != null && rawName.isNotEmpty) ? rawName : null,
    );
  }

  static String encodeProfile(Profile p) => jsonEncode({
    'id': p.id,
    'key': p.key.encrypted,
    'pin': p.key.pin,
    'encrypt_type': p.key.format.encryptType,
    if (p.mac != null) 'mac': p.mac,
    if (p.name != null) 'name': p.name,
  });

  Future<Profile?> read() async {
    final s = await _store.read(key: _entry);
    if (s == null) return null;
    return decodeProfile(s);
  }

  Future<void> save(Profile p) =>
      _store.write(key: _entry, value: encodeProfile(p));

  static const _preferences = 'scooter.dashboard.v1';
  Future<Preferences> preferences() async {
    final raw = await _store.read(key: _preferences);
    return raw == null ? const Preferences() : Preferences.decode(raw);
  }

  Future<void> savePreferences(Preferences value) =>
      _store.write(key: _preferences, value: value.encode());

  Future<void> delete() => _store.delete(key: _entry);
}

class Preferences {
  static const minKeepAliveMinutes = 5;
  static const maxKeepAliveMinutes = 180;
  static const defaultKeepAliveMinutes = 30;
  static const defaultAutoConnectMinutes = 60;
  static const keepAliveChoices = [15, 30, 45, 60, 120, 180];

  final double divider;
  final Finish finish;
  final MotorSound motorSound;
  final bool glass, alerts, showBattery, lockLight, unlockLight;

  /// Background keep-alive and auto-reconnect while the scooter is locked.
  final bool stayConnectedWhenLocked;
  final int lockKeepAliveMinutes;

  /// Auto-connect and keep connection alive in background from last activity
  /// (app open/resume or motor unlock).
  final bool autoConnectInBackground;
  final int autoConnectMinutes;

  /// Keep the Android background service running if swiped from Recents.
  final bool surviveRecents;

  /// Latch controls: handle shape, the full-width Lock button and the logo.
  final bool wideLatch, fillUnlocked, frontWheelLogo, logoMotion;
  const Preferences({
    this.divider = 2,
    this.finish = Finish.night2,
    this.motorSound = MotorSound.metal,
    this.glass = true,
    this.alerts = true,
    this.stayConnectedWhenLocked = false,
    this.lockKeepAliveMinutes = defaultKeepAliveMinutes,
    this.autoConnectInBackground = false,
    this.autoConnectMinutes = defaultAutoConnectMinutes,
    this.surviveRecents = false,
    this.showBattery = false,
    this.lockLight = true,
    this.unlockLight = true,
    this.wideLatch = false,
    this.fillUnlocked = false,
    this.frontWheelLogo = false,
    this.logoMotion = true,
  });

  static int clampKeepAliveMinutes(Object? raw) {
    if (raw is! num || !raw.isFinite) return defaultKeepAliveMinutes;
    return raw.round().clamp(minKeepAliveMinutes, maxKeepAliveMinutes);
  }

  static int clampAutoConnectMinutes(Object? raw) {
    if (raw is! num || !raw.isFinite) return defaultAutoConnectMinutes;
    return raw.round().clamp(minKeepAliveMinutes, maxKeepAliveMinutes);
  }

  static String formatKeepAlive(int minutes) {
    if (minutes < 60) return '${minutes}m';
    final hours = minutes ~/ 60;
    final rem = minutes % 60;
    return rem == 0 ? '${hours}h' : '${hours}h ${rem}m';
  }

  factory Preferences.decode(String raw) {
    final map = jsonDecode(raw) as Map;
    final rawDivider = map['divider'];
    final divisor = rawDivider is num ? rawDivider.toDouble() : null;
    return Preferences(
      motorSound: MotorSound.values.firstWhere(
        (s) => s.name == map['motorSound'],
        orElse: () => MotorSound.metal,
      ),
      finish: _finish(map),
      divider: divisor != null && divisor.isFinite && divisor > 0 ? divisor : 2,
      glass: map['glass'] != false,
      alerts: map['alerts'] != false,
      stayConnectedWhenLocked: map['stayConnectedWhenLocked'] == true,
      lockKeepAliveMinutes: clampKeepAliveMinutes(map['lockKeepAliveMinutes']),
      autoConnectInBackground: map['autoConnectInBackground'] == true,
      autoConnectMinutes: clampAutoConnectMinutes(map['autoConnectMinutes']),
      surviveRecents: map['surviveRecents'] == true,
      // Before version 3 this was on by default, so a saved "on" was rarely a
      // choice. It starts off once and is kept from then on.
      showBattery: _version(map) >= 3 && map['showBattery'] == true,
      lockLight: map['lockLight'] != false,
      unlockLight: map['unlockLight'] != false,
      wideLatch: map['wideLatch'] == true,
      fillUnlocked: map['fillUnlocked'] == true,
      frontWheelLogo: map['frontWheelLogo'] == true,
      logoMotion: map['logoMotion'] != false,
    );
  }

  static num _version(Map map) => map['look'] is num ? map['look'] as num : 1;

  // Settings saved before Glass v2 move to its matching mode once. Any theme
  // chosen since then, and Original at any time, is kept as it is.
  static Finish _finish(Map map) {
    final saved = Finish.values.asNameMap()[map['finish']];
    if (_version(map) >= 2) return saved ?? Finish.night2;
    return switch (saved) {
      Finish.original => Finish.original,
      Finish.light => Finish.day2,
      _ => Finish.night2,
    };
  }

  String encode() => jsonEncode({
    'look': 3,
    'divider': divider,
    'finish': finish.name,
    'motorSound': motorSound.name,
    'glass': glass,
    'alerts': alerts,
    'stayConnectedWhenLocked': stayConnectedWhenLocked,
    'lockKeepAliveMinutes': clampKeepAliveMinutes(lockKeepAliveMinutes),
    'autoConnectInBackground': autoConnectInBackground,
    'autoConnectMinutes': clampAutoConnectMinutes(autoConnectMinutes),
    'surviveRecents': surviveRecents,
    'showBattery': showBattery,
    'lockLight': lockLight,
    'unlockLight': unlockLight,
    'wideLatch': wideLatch,
    'fillUnlocked': fillUnlocked,
    'frontWheelLogo': frontWheelLogo,
    'logoMotion': logoMotion,
  });
}

enum WatchPhase { off, connected, searching, outOfRange, reconnecting }

typedef Snapshot = ({bool locked, int? battery, double? range, double? total});
double? distance(List<int>? v) {
  final km = scaledFloat(v);
  return km != null && km >= 0 ? km : null;
}

Future<bool> lockState(Session session) async {
  final f = await session.read(Field.lock);
  if (f == null || f.length != 1 || f.first > 1) {
    throw const Trouble(
      'Could not confirm the motor lock. Refresh before riding.',
    );
  }
  return f.first == 1;
}

class _BackgroundMotorCancelled extends Trouble {
  const _BackgroundMotorCancelled()
    : super('Action cancelled while the app was in the background.');
}

// Read the current state on every action. Never invert a cached value.
Future<bool> applyLock(
  Session session,
  bool desired, {
  required bool Function() foreground,
  required void Function() writing,
}) async {
  final current = await lockState(session);
  if (current == desired) return current;
  final riding = await session.read(Field.riding);
  if (riding == null || riding.length != 1 || riding.first != 0) {
    throw const Trouble(
      'Unable to confirm idle. Park the scooter and reconnect before trying again.',
    );
  }
  if (!foreground()) {
    throw const _BackgroundMotorCancelled();
  }
  writing();
  await session.setLocked(desired);
  if (await lockState(session) != desired) {
    throw const Trouble('Change not confirmed. Check the scooter and refresh.');
  }
  return desired;
}

class Dashboard extends ChangeNotifier {
  Dashboard({
    Radio? radio,
    Vault? vault,
    ChargeNotifications? notifications,
    AppIcon? appIcon,
    DateTime Function()? clock,
    List<Duration>? reconnectDelays,
    Duration? backgroundPollInterval,
    Duration? maxOutOfRangeDuration,
    Duration? motorBackgroundGrace,
  }) : radio = radio ?? Radio(),
       notifications = notifications ?? ChargeNotifications(),
       appIcon = appIcon ?? AppIcon(),
       vault = vault ?? Vault(),
       _clock = clock ?? DateTime.now,
       _reconnectDelays = reconnectDelays ?? _defaultReconnectDelays,
       _backgroundPollInterval =
           backgroundPollInterval ?? const Duration(seconds: 15),
       _maxOutOfRangeDuration =
           maxOutOfRangeDuration ?? const Duration(hours: 3),
       _motorBackgroundGrace =
           motorBackgroundGrace ?? _defaultMotorBackgroundGrace {
    this.notifications.attachDisconnectHandler(
      () => unawaited(disconnectFromNotification()),
    );
  }
  static const _defaultReconnectDelays = [
    Duration(seconds: 10),
    Duration(seconds: 15),
    Duration(seconds: 25),
    Duration(seconds: 45),
  ];
  static const _defaultMotorBackgroundGrace = Duration(milliseconds: 1000);
  final ChargeNotifications notifications;
  final AppIcon appIcon;
  final DateTime Function() _clock;
  final List<Duration> _reconnectDelays;
  final Duration _backgroundPollInterval;
  final Duration _maxOutOfRangeDuration;
  final Duration _motorBackgroundGrace;
  final appearance = ValueNotifier(Finish.night2);
  Preferences _preferences = const Preferences();
  Preferences get preferences => _preferences;
  ThemeAssets? _assets;
  ThemeAssets? get assets => _assets;
  bool _prepared = false;
  bool _disposed = false;

  // main awaits this before runApp. Headless sessions can start without
  // constructing a renderer or decoding any images.
  Future<void> prepareAppearance() async {
    if (_prepared) return;
    await _restorePreferences();
    unawaited(refreshAppIcon());
    final loaded = await _load(preferences.finish);
    if (_disposed) {
      loaded?.dispose();
      return;
    }
    _prepared = true;
    _assets = loaded;
    appearance.value = preferences.finish;
  }

  /// Active launcher icon reported by the OS (`false` = rear wheel default,
  /// `true` = front wheel). Read-only on startup; never auto-mutated.
  bool frontWheelIcon = false;
  int _iconSeq = 0;
  int _iconInFlight = 0;
  Future<void> _iconQueue = Future.value();
  bool get switchingAppIcon => _iconInFlight > 0;

  Future<void> refreshAppIcon() async {
    final seq = _iconSeq;
    try {
      final active = await appIcon.current();
      if (_disposed || seq != _iconSeq) return;
      if (frontWheelIcon != active) {
        frontWheelIcon = active;
        notifyListeners();
      }
    } catch (_) {
      // Keep the last known icon if the platform query fails transiently.
    }
  }

  Future<void> selectAppIcon(bool front) {
    final seq = ++_iconSeq;
    if (frontWheelIcon != front) {
      frontWheelIcon = front;
      notifyListeners();
    }
    _iconInFlight++;
    final write = _iconQueue.then((_) async {
      try {
        if (_disposed || seq != _iconSeq) return;
        final applied = await appIcon.select(front);
        if (_disposed || seq != _iconSeq) return;
        if (frontWheelIcon != applied) {
          frontWheelIcon = applied;
          notifyListeners();
        }
      } catch (e) {
        var actual = false;
        try {
          actual = await appIcon.current();
        } catch (_) {}
        if (!_disposed && seq == _iconSeq) {
          frontWheelIcon = actual;
          notifyListeners();
        }
        if (seq == _iconSeq) rethrow;
      } finally {
        _iconInFlight--;
      }
    });
    _iconQueue = write.catchError((Object _) {});
    return write;
  }

  Future<void> _restorePreferences() async {
    try {
      _preferences = await vault.preferences();
    } catch (_) {
      // Missing, inaccessible or corrupt display settings never block login.
      _preferences = const Preferences();
    }
  }

  Future<ThemeAssets?> _load(Finish finish) async {
    final skin = finish.skin;
    if (skin != null) return skin.load(_assets);
    // Original can also opt into the magnetic slider.
    await loadGlass();
    return null;
  }

  @override
  void dispose() {
    _disposed = true;
    notifications.attachDisconnectHandler(null);
    unawaited(release());
    _assets?.dispose();
    appearance.dispose();
    super.dispose();
  }

  ChargeStats stats = const ChargeStats();
  ChargeAlert _alert = ChargeAlert();
  bool get chargeReached => preferences.alerts && _alert.reached;
  bool monitoring = false;
  WatchPhase watchPhase = WatchPhase.off;
  DateTime? parkUntil;
  DateTime? _outOfRangeSince;
  bool _userDisconnected = false;
  bool _parkExpired = false;
  bool _autoConnectExpired = false;
  bool _connecting = false;
  bool _connectingForeground = false;
  bool _warmMotorInFlight = false;
  bool _motorGraceExpired = false;
  bool _sessionLive = false;
  DateTime? autoConnectUntil;
  Timer? _parkExpiryTimer,
      _autoConnectExpiryTimer,
      _reconnectTimer,
      _motorGraceTimer;
  int _reconnectAttempts = 0;
  int _watchSeq = 0;
  Future<void>? _startingWatch;
  Future<void>? _reconnecting;
  ScanToken? _backgroundScan;
  ScanToken? _foregroundScan;
  Completer<void>? _readDone;
  bool _forgetting = false;
  WatchNotice? _lastNotice;
  double? get range =>
      data?.range == null ? null : data!.range! / preferences.divider;

  DateTime _now() => _clock();

  bool get _outOfRangeExpired =>
      _outOfRangeSince != null &&
      _now().difference(_outOfRangeSince!) >= _maxOutOfRangeDuration;

  bool get _activelyCharging => _sessionLive && stats.charging == true;

  bool get _chargeWatchWanted =>
      _sessionLive &&
      preferences.alerts &&
      stats.charging == true &&
      data?.battery != null &&
      data!.battery! < ChargeAlert.threshold;

  bool get _lockWatchWanted =>
      _sessionLive &&
      preferences.stayConnectedWhenLocked &&
      data?.locked == true &&
      !_parkExpired &&
      parkUntil != null &&
      _now().isBefore(parkUntil!);

  bool get _autoConnectWanted =>
      preferences.autoConnectInBackground &&
      !_autoConnectExpired &&
      autoConnectUntil != null &&
      _now().isBefore(autoConnectUntil!);

  bool get _shouldKeepAlive =>
      !demo &&
      paired &&
      !_userDisconnected &&
      !_outOfRangeExpired &&
      (_lockWatchWanted || _chargeWatchWanted || _autoConnectWanted);

  /// Whether the user can manually disconnect an active BLE session or watch.
  bool get canDisconnect =>
      !demo && (_warm != null || monitoring || _reconnecting != null);

  /// Whether background watch is currently active for the locked parking timer.
  bool get lockWatchActive => monitoring && _lockWatchWanted;

  /// Whether background watch is currently active for the auto-connect window.
  bool get autoConnectActive => monitoring && _autoConnectWanted;

  int? _minutesUntil(DateTime? until) {
    if (until == null) return null;
    final secs = until.difference(_now()).inSeconds;
    if (secs <= 0) return null;
    return math.max(1, (secs + 59) ~/ 60);
  }

  int? _lockMinutesRemaining() =>
      _lockWatchWanted ? _minutesUntil(parkUntil) : null;

  int? _autoConnectMinutesRemaining() =>
      _autoConnectWanted ? _minutesUntil(autoConnectUntil) : null;

  /// Minutes remaining in the current locked-scooter keep-alive window.
  int? get lockWatchMinutesLeft =>
      lockWatchActive ? _lockMinutesRemaining() : null;

  /// Minutes remaining in the current auto-connect background window.
  int? get autoConnectMinutesLeft =>
      autoConnectActive ? _autoConnectMinutesRemaining() : null;

  void _armParkTimerIfNeeded({bool reset = false}) {
    if (reset) _parkExpired = false;
    if (!_sessionLive ||
        !preferences.stayConnectedWhenLocked ||
        data?.locked != true ||
        _userDisconnected ||
        _parkExpired ||
        demo ||
        !paired ||
        (_warm == null && !monitoring)) {
      _clearParkTimer();
      return;
    }
    final now = _now();
    if (reset || parkUntil == null) {
      parkUntil = now.add(Duration(minutes: preferences.lockKeepAliveMinutes));
    }
    final remaining = parkUntil!.difference(now);
    _parkExpiryTimer?.cancel();
    if (remaining <= Duration.zero) {
      _onParkExpired();
      return;
    }
    _parkExpiryTimer = Timer(remaining, _onParkExpired);
  }

  void _clearParkTimer() {
    _parkExpiryTimer?.cancel();
    _parkExpiryTimer = null;
    parkUntil = null;
  }

  void _onParkExpired() {
    _parkExpired = true;
    _clearParkTimer();
    if (_disposed) return;
    if (_chargeWatchWanted || _autoConnectWanted) {
      unawaited(_syncWatch(canStart: false));
    } else {
      _stopMonitoring();
      if (!foreground) {
        unawaited(release());
      } else {
        notifyListeners();
      }
    }
  }

  void _armAutoConnectTimer({bool reset = false}) {
    if (reset) _autoConnectExpired = false;
    if (!preferences.autoConnectInBackground ||
        _userDisconnected ||
        _autoConnectExpired ||
        demo ||
        !paired ||
        _activelyCharging) {
      _clearAutoConnectTimer();
      return;
    }
    final now = _now();
    if (reset || autoConnectUntil == null) {
      autoConnectUntil = now.add(
        Duration(minutes: preferences.autoConnectMinutes),
      );
    }
    final remaining = autoConnectUntil!.difference(now);
    _autoConnectExpiryTimer?.cancel();
    if (remaining <= Duration.zero) {
      _onAutoConnectExpired();
      return;
    }
    _autoConnectExpiryTimer = Timer(remaining, _onAutoConnectExpired);
  }

  void _clearAutoConnectTimer() {
    _autoConnectExpiryTimer?.cancel();
    _autoConnectExpiryTimer = null;
    autoConnectUntil = null;
  }

  void _onAutoConnectExpired() {
    _autoConnectExpired = true;
    _clearAutoConnectTimer();
    if (_disposed) return;
    if (_lockWatchWanted || _chargeWatchWanted) {
      unawaited(_syncWatch(canStart: false));
    } else {
      _stopMonitoring();
      if (!foreground) {
        unawaited(release());
      } else {
        notifyListeners();
      }
    }
  }

  String _hhmm(DateTime dt) =>
      '${dt.hour.toString().padLeft(2, '0')}:${dt.minute.toString().padLeft(2, '0')}';

  WatchNotice _buildNotice() {
    final lockActive = _lockWatchWanted;
    final chargeActive = _chargeWatchWanted;
    final autoActive = _autoConnectWanted;
    final bat = _sessionLive ? data?.battery : null;
    final km = _sessionLive ? range : null;
    final seen = _sessionLive ? updated : null;
    final leftMin = lockActive
        ? _lockMinutesRemaining()
        : (autoActive ? _autoConnectMinutesRemaining() : null);
    final timeLeftLabel = leftMin == null
        ? null
        : '${Preferences.formatKeepAlive(leftMin)} left';
    final rangeLabel = km == null ? null : '~${km.toStringAsFixed(0)} km';
    final statusKey = switch (watchPhase) {
      WatchPhase.connected => 'connected',
      WatchPhase.reconnecting => 'reconnecting',
      WatchPhase.searching => 'searching',
      _ => 'outOfRange',
    };

    final String title;
    if (watchPhase == WatchPhase.searching) {
      title = 'Looking for scooter…';
    } else if (watchPhase == WatchPhase.reconnecting) {
      title = lockActive && chargeActive
          ? 'Locked & charging · Reconnecting…'
          : lockActive
          ? 'Scooter locked · Reconnecting…'
          : chargeActive
          ? 'Charging · Reconnecting…'
          : 'Scooter · Reconnecting…';
    } else if (watchPhase == WatchPhase.outOfRange) {
      title = lockActive && chargeActive
          ? 'Locked & charging · Out of range'
          : lockActive
          ? 'Scooter locked · Out of range'
          : chargeActive
          ? 'Charging · Out of range'
          : 'Scooter · Out of range';
    } else {
      title = lockActive && chargeActive
          ? 'Locked & charging${bat == null ? '' : ' $bat%'}'
          : lockActive
          ? 'Scooter locked · Ready'
          : chargeActive
          ? 'Charging${bat == null ? '' : ' $bat%'} · 90% alert active'
          : 'Scooter connected · Ready';
    }

    final parts = <String>[];
    final detailParts = <String>[];
    if (watchPhase == WatchPhase.connected) {
      if (bat != null) parts.add('$bat%');
      if (rangeLabel != null) parts.add(rangeLabel);
      if (lockActive && chargeActive) parts.add('90% alert active');
      if (timeLeftLabel != null) {
        parts.add(timeLeftLabel);
        detailParts.add(timeLeftLabel);
      } else if (chargeActive) {
        detailParts.add('90% alert active');
      }
      parts.add('Tap to open');
      detailParts.add('Tap to open');
    } else if (watchPhase == WatchPhase.searching) {
      parts.add('Power on scooter to connect');
      detailParts.add('Power on scooter to connect');
      if (timeLeftLabel != null) {
        parts.add(timeLeftLabel);
        detailParts.add(timeLeftLabel);
      }
    } else if (watchPhase == WatchPhase.reconnecting) {
      if (bat != null) parts.add('Last $bat%');
      parts.add('Preparing Bluetooth session…');
      detailParts.add('Preparing Bluetooth session…');
      if (timeLeftLabel != null) detailParts.add(timeLeftLabel);
    } else {
      if (seen != null) {
        parts.add('Last seen ${_hhmm(seen)}');
        detailParts.add('Last seen ${_hhmm(seen)}');
      }
      if (bat != null) parts.add('$bat%');
      if (timeLeftLabel != null) {
        parts.add(timeLeftLabel);
        detailParts.add(timeLeftLabel);
      } else if (chargeActive) {
        parts.add('Waiting nearby for 90% alert');
        detailParts.add('Waiting nearby for 90% alert');
      } else {
        parts.add('Waiting nearby');
        detailParts.add('Waiting nearby');
      }
    }
    return WatchNotice(
      title: title,
      text: parts.join(' · '),
      status: statusKey,
      locked: _sessionLive ? data?.locked : null,
      charging: _activelyCharging,
      battery: bat,
      rangeLabel: rangeLabel,
      timeLeftLabel: timeLeftLabel,
      detail: detailParts.join(' · '),
      frontWheelLogo: preferences.frontWheelLogo,
    );
  }

  // A fast sequence of toggles must reach secure storage in order, even
  // when the settings route is already closing.
  Future<void> _saving = Future.value();
  Finish? _requested;
  Future<void> savePreferences(Preferences value) {
    final finish = value.finish;
    _requested = finish;
    final write = _saving.then((_) async {
      // Coalesce superseded choices, including a return to the active theme
      // while a different set of images is still being decoded.
      if (_disposed || finish != _requested) return;
      final changing = finish != preferences.finish;
      final next = changing ? await _load(finish) : null;
      var published = false;
      late final bool prevStay;
      late final int prevMinutes;
      late final bool prevAuto;
      late final int prevAutoMinutes;
      try {
        if (_disposed || finish != _requested) return;
        await vault.savePreferences(value);
        if (_disposed || finish != _requested) return;
        prevStay = _preferences.stayConnectedWhenLocked;
        prevMinutes = _preferences.lockKeepAliveMinutes;
        prevAuto = _preferences.autoConnectInBackground;
        prevAutoMinutes = _preferences.autoConnectMinutes;
        _preferences = value;
        if (changing) {
          final previous = _assets;
          _assets = next;
          published = true;
          appearance.value = finish;
          // Routes below Settings also rebuild. Their old painters and
          // shaders stay valid through the frame that replaces them.
          if (previous != null) {
            SchedulerBinding.instance.addPostFrameCallback(
              (_) => previous.dispose(),
            );
          }
        }
      } finally {
        if (!published) next?.dispose();
      }
      if (!value.alerts) _alert = ChargeAlert();
      unawaited(notifications.setSurviveRecents(value.surviveRecents));
      if (!demo) {
        final resetPark =
            (!prevStay && value.stayConnectedWhenLocked) ||
            (value.stayConnectedWhenLocked &&
                prevMinutes != value.lockKeepAliveMinutes &&
                data?.locked == true);
        if (value.stayConnectedWhenLocked && !prevStay) {
          _userDisconnected = false;
        }
        if (resetPark) _parkExpired = false;
        _armParkTimerIfNeeded(reset: resetPark);

        final resetAuto =
            (!prevAuto && value.autoConnectInBackground) ||
            (value.autoConnectInBackground &&
                prevAutoMinutes != value.autoConnectMinutes);
        if (!value.autoConnectInBackground) {
          _clearAutoConnectTimer();
        } else if (resetAuto) {
          _userDisconnected = false;
          _autoConnectExpired = false;
          _armAutoConnectTimer(reset: true);
        }

        await _checkAlert();
        if (!foreground &&
            !monitoring &&
            _warm != null &&
            _backgroundRelease?.isActive != true) {
          await release();
        }
      }
      if (!_disposed) notifyListeners();
    });
    _saving = write.catchError((Object _) {});
    return write;
  }

  Future<void> _checkAlert() async {
    final level = data?.battery;
    final charging = stats.charging;
    if (_activelyCharging) {
      _autoConnectExpired = true;
      _clearAutoConnectTimer();
    }
    if (preferences.alerts && _alert.observe(charging, level)) {
      unawaited(notifications.alert(level!));
    }
    await _syncWatch(
      canStart:
          foreground && (_warm != null || monitoring || _autoConnectWanted),
    );
  }

  Future<void> _syncWatch({required bool canStart}) async {
    if (_startingWatch != null) {
      await _startingWatch;
      if (_disposed) return;
    }
    _armParkTimerIfNeeded();
    if (!_shouldKeepAlive ||
        (_warm == null && !monitoring && !_autoConnectWanted)) {
      _stopMonitoring();
      return;
    }
    watchPhase = _warm != null
        ? WatchPhase.connected
        : (_connecting
              ? WatchPhase.reconnecting
              : (!_sessionLive && _autoConnectWanted
                    ? WatchPhase.searching
                    : WatchPhase.outOfRange));
    final notice = _buildNotice();
    if (!monitoring) {
      if (!canStart) {
        watchPhase = WatchPhase.off;
        return;
      }
      final seq = ++_watchSeq;
      final done = Completer<void>();
      _startingWatch = done.future;
      try {
        final started = await notifications.startWatch(notice);
        if (seq != _watchSeq || _disposed) {
          if (started) await notifications.stop();
          return;
        }
        if (started && _shouldKeepAlive) {
          monitoring = true;
          _lastNotice = notice;
        } else {
          if (started) await notifications.stop();
          monitoring = false;
          watchPhase = WatchPhase.off;
          _lastNotice = null;
          _clearParkTimer();
          _clearAutoConnectTimer();
        }
      } finally {
        if (identical(_startingWatch, done.future)) _startingWatch = null;
        if (!done.isCompleted) done.complete();
      }
    } else if (_lastNotice != notice) {
      _lastNotice = notice;
      unawaited(notifications.updateWatch(notice));
    }
  }

  Future<void> _prestartWatchForMotor(bool desired) async {
    if (monitoring || !foreground || _disposed || demo || !paired) return;
    final wanted =
        !_outOfRangeExpired &&
        ((desired && preferences.stayConnectedWhenLocked) ||
            (!desired &&
                preferences.autoConnectInBackground &&
                !_activelyCharging) ||
            (_autoConnectWanted && !_activelyCharging) ||
            _chargeWatchWanted);
    if (!wanted) return;
    if (_startingWatch != null) {
      await _startingWatch;
      if (_disposed || monitoring || !foreground) return;
    }
    final notice = WatchNotice(
      title: desired ? 'Locking scooter…' : 'Unlocking scooter…',
      text: 'Keeping Bluetooth ready…',
      status: 'connected',
      locked: data?.locked,
      charging: _activelyCharging,
      battery: _sessionLive ? data?.battery : null,
      rangeLabel: _sessionLive && range != null
          ? '~${range!.toStringAsFixed(0)} km'
          : null,
      detail: 'Keeping Bluetooth ready…',
      frontWheelLogo: preferences.frontWheelLogo,
    );
    final seq = ++_watchSeq;
    final done = Completer<void>();
    _startingWatch = done.future;
    try {
      final started = await notifications.startWatch(
        notice,
        promptPermission: false,
      );
      if (seq != _watchSeq || _disposed) {
        if (started) await notifications.stop();
        return;
      }
      if (started) {
        monitoring = true;
        _lastNotice = notice;
      }
    } finally {
      if (identical(_startingWatch, done.future)) _startingWatch = null;
      if (!done.isCompleted) done.complete();
    }
  }

  void _cancelReconnect() {
    _reconnectTimer?.cancel();
    _reconnectTimer = null;
    _backgroundScan?.cancel();
  }

  void _stopMonitoring() {
    _watchSeq++;
    _cancelReconnect();
    _reconnectAttempts = 0;
    _outOfRangeSince = null;
    _connecting = false;
    if (_warm == null) _sessionLive = false;
    watchPhase = WatchPhase.off;
    _lastNotice = null;
    if (monitoring) unawaited(notifications.stop());
    monitoring = false;
    _clearParkTimer();
    _clearAutoConnectTimer();
  }

  /// Stops background auto-reconnect and releases Bluetooth immediately.
  Future<void> disconnect() => disconnectFromNotification();

  /// Called when disconnecting from Settings or Android FGS timeout/teardown.
  Future<void> disconnectFromNotification() async {
    _userDisconnected = true;
    _clearParkTimer();
    _clearAutoConnectTimer();
    await release();
    if (_disposed) return;
    error = 'Disconnected. Tap Reconnect when nearby.';
    notifyListeners();
  }

  final Radio radio;
  final Vault vault;
  String? device, scooterMac, scooterName, progress, error;
  KeyFormat? savedFormat;
  bool loading = true, demo = false, foreground = true;
  int _generation = 0;
  // Only one SPEC transfer may be in flight. A manual action takes priority
  // after the current poll field, without dropping the authenticated link.
  Session? _warm;
  Timer? _pollTimer, _backgroundRelease;
  static const _grace = Duration(seconds: 5);
  Completer<void>? _readResume;

  void _endMotorGrace() {
    _motorGraceTimer?.cancel();
    _motorGraceTimer = null;
  }

  void _endGrace() {
    _endMotorGrace();
    _backgroundRelease?.cancel();
    _backgroundRelease = null;
    _readResume?.complete();
    _readResume = null;
  }

  Future<void>? _polling;
  Future<void> _closing = Future.value();
  Future<void> release() {
    _warmMotorInFlight = false;
    _foregroundScan?.cancel();
    _endGrace();
    return _releaseLink();
  }

  // Opening a fresh link must not interrupt the operation that requested it.
  Future<void> _releaseLink({bool keepWatch = false}) {
    _pollTimer?.cancel();
    final previous = _warm;
    _warm = null;
    if (!keepWatch) {
      _stopMonitoring();
    } else {
      _cancelReconnect();
    }
    if (previous != null) _closing = previous.link.close();
    return _closing;
  }

  int _pulses = 0;
  // An idle GATT connection can outlive the scooter's SPEC session.
  // Read one small property between telemetry rounds so it stays responsive.
  void _schedulePoll({bool afterWrite = false}) {
    _pollTimer?.cancel();
    if (_warm == null || (!foreground && !monitoring)) return;
    final interval = afterWrite
        ? const Duration(milliseconds: 350)
        : (foreground ? const Duration(seconds: 3) : _backgroundPollInterval);
    final telemetryEvery = foreground ? 4 : (_chargeWatchWanted ? 1 : 4);
    _pollTimer = Timer(interval, () async {
      if (busy || _warm == null) return;
      await _startPoll(telemetry: !afterWrite && ++_pulses >= telemetryEvery);
    });
  }

  Future<void> _startPoll({required bool telemetry}) async {
    if (_warm == null || busy || _polling != null) return;
    _polling = _poll(_warm!, telemetry: telemetry);
    try {
      await _polling;
    } finally {
      _polling = null;
      if (!busy) _schedulePoll();
    }
  }

  void _scheduleReconnect() {
    _reconnectTimer?.cancel();
    if (_disposed || !monitoring || _warm != null) {
      return;
    }
    if (!_shouldKeepAlive) {
      final expired = _outOfRangeExpired;
      _stopMonitoring();
      if (expired) {
        error = 'Out of range limit reached. Tap Reconnect when nearby.';
      }
      notifyListeners();
      return;
    }
    final idx = math.min(_reconnectAttempts, _reconnectDelays.length - 1);
    var wait = _reconnectDelays[idx];
    if (_outOfRangeSince != null) {
      final remaining =
          _maxOutOfRangeDuration - _now().difference(_outOfRangeSince!);
      if (remaining <= Duration.zero) {
        _stopMonitoring();
        error = 'Out of range limit reached. Tap Reconnect when nearby.';
        notifyListeners();
        return;
      }
      if (wait > remaining) wait = remaining;
    }
    _reconnectTimer = Timer(wait, () {
      _reconnectTimer = null;
      unawaited(_attemptBackgroundReconnect());
    });
  }

  /// Read-only background reconnect triggered after a BLE drop while
  /// [_shouldKeepAlive] is true (locked parking window or charging below 90%).
  /// Never writes to the motor.
  Future<void> _attemptBackgroundReconnect() async {
    if (_disposed ||
        busy ||
        foreground ||
        !monitoring ||
        _warm != null ||
        _reconnecting != null) {
      return;
    }
    if (!_shouldKeepAlive) {
      final expired = _outOfRangeExpired;
      _stopMonitoring();
      if (expired) {
        error = 'Out of range limit reached. Tap Reconnect when nearby.';
      }
      notifyListeners();
      return;
    }
    final token = _backgroundScan = ScanToken();
    final task = _runBackgroundReconnect(token);
    _reconnecting = task;
    try {
      await task;
    } finally {
      if (identical(_reconnecting, task)) {
        _reconnecting = null;
        _backgroundScan = null;
        if (!_disposed &&
            !foreground &&
            monitoring &&
            !busy &&
            _warm == null &&
            _reconnectTimer == null) {
          _scheduleReconnect();
        }
      }
    }
  }

  Future<void> _runBackgroundReconnect(ScanToken token) async {
    final generation = _generation;
    bool stillValid() =>
        !token.cancelled &&
        !_disposed &&
        !foreground &&
        generation == _generation &&
        !busy &&
        monitoring &&
        _shouldKeepAlive;

    Link? link;
    try {
      final profile = await vault.read();
      if (!stillValid()) return;
      final owner = profile?.key;
      if (profile == null || owner == null || !owner.valid) {
        _stopMonitoring();
        return;
      }
      final found = await radio.findScooter(
        ScanRequest(
          token: token,
          background: true,
          expectedId: profile.id,
          expectedMac: profile.mac,
          beforeStart: () async {
            if (!stillValid()) throw const ScanCancelled();
          },
        ),
      );
      if (!stillValid()) return;
      _connecting = true;
      watchPhase = WatchPhase.reconnecting;
      unawaited(_syncWatch(canStart: false));
      notifyListeners();
      link = await radio.connect(found.id);
      if (!stillValid()) return;
      final session = Session(link);
      await session.authenticate(owner);
      if (!stillValid()) return;

      final locked = await lockState(session);
      if (!stillValid()) return;
      final values = <Field, List<int>?>{};
      for (final field in _telemetry) {
        if (!stillValid()) return;
        values[field] = await session.read(field);
      }
      if (!stillValid()) return;

      _publish(locked, values);
      updated = _now();
      _outOfRangeSince = null;
      error = null;
      unawaited(_widget(locked));
      if (stats.charging == true) {
        _autoConnectExpired = true;
        _clearAutoConnectTimer();
      }
      if (preferences.alerts && _alert.observe(stats.charging, data?.battery)) {
        unawaited(notifications.alert(data!.battery!));
      }
      if (locked && preferences.stayConnectedWhenLocked) {
        _armParkTimerIfNeeded();
      }
      if (_shouldKeepAlive) {
        _warm = session;
        link = null;
        _connecting = false;
        _reconnectAttempts = 0;
        watchPhase = WatchPhase.connected;
        await _syncWatch(canStart: false);
        _schedulePoll();
      } else {
        // Scooter returned unlocked and/or >= 90% / unplugged: stop cleanly.
        _stopMonitoring();
      }
      if (!_disposed) notifyListeners();
    } catch (_) {
      _connecting = false;
      if (token.cancelled || _disposed || generation != _generation) return;
      if (monitoring && _shouldKeepAlive && !foreground && !busy) {
        // A timer cancelled by resume or a manual attempt is not a failed scan.
        _reconnectAttempts++;
        watchPhase = !_sessionLive && _autoConnectWanted
            ? WatchPhase.searching
            : WatchPhase.outOfRange;
        _outOfRangeSince ??= _now();
        error = !_sessionLive && _autoConnectWanted
            ? 'Looking for your scooter in the background…'
            : 'Out of range. Reconnecting when nearby…';
        await _syncWatch(canStart: false);
        _scheduleReconnect();
        notifyListeners();
      } else if (!_shouldKeepAlive) {
        final expired = _outOfRangeExpired;
        _stopMonitoring();
        if (expired) {
          error = 'Out of range limit reached. Tap Reconnect when nearby.';
        }
        if (!_disposed) notifyListeners();
      }
    } finally {
      _connecting = false;
      try {
        await link?.close();
      } catch (_) {}
    }
  }

  static const _telemetry = [
    Field.battery,
    Field.range,
    Field.total,
    Field.charging,
    Field.voltage,
    Field.current,
    Field.power,
    Field.cycles,
    Field.health,
  ];

  void _publish(bool locked, Map<Field, List<int>?> values) {
    _sessionLive = true;
    data = (
      locked: locked,
      battery: singleByte(values[Field.battery], max: 100),
      range: distance(values[Field.range]),
      total: distance(values[Field.total]),
    );
    stats = ChargeStats.decode(values);
    _pulses = 0;
  }

  Future<void> _poll(Session session, {required bool telemetry}) async {
    bool active() => session == _warm && !busy && (foreground || monitoring);
    try {
      if (!telemetry) {
        final locked = await lockState(session);
        if (!active()) return;
        final previous = data!;
        updated = _now();
        _outOfRangeSince = null;
        if (previous.locked != locked) {
          data = (
            locked: locked,
            battery: previous.battery,
            range: previous.range,
            total: previous.total,
          );
          unawaited(_widget(locked));
          await _syncWatch(canStart: foreground);
        } else if (monitoring) {
          await _syncWatch(canStart: false);
        }
        if (!foreground &&
            !monitoring &&
            _backgroundRelease?.isActive != true) {
          await release();
        }
        notifyListeners();
        return;
      }
      final values = <Field, List<int>?>{};
      for (final field in _telemetry) {
        if (!active()) return;
        values[field] = await session.read(field);
      }
      if (!active()) return;
      _publish(data!.locked, values);
      updated = _now();
      _outOfRangeSince = null;
      if (foreground) radio.boost(session.link);
      await _checkAlert();
      if (!foreground && !monitoring && _backgroundRelease?.isActive != true) {
        await release();
      }
    } catch (_) {
      if (session != _warm) return;
      final keepAlive = monitoring && _shouldKeepAlive;
      if (keepAlive) {
        _warm = null;
        _pollTimer?.cancel();
        unawaited(session.link.close());
        if (busy) return;
        watchPhase = WatchPhase.outOfRange;
        _outOfRangeSince ??= _now();
        if (!foreground) {
          error = 'Out of range. Reconnecting when nearby…';
          await _syncWatch(canStart: false);
          _scheduleReconnect();
        } else {
          error =
              'Connection lost. Tap Reconnect or minimize to auto-reconnect.';
          await _syncWatch(canStart: false);
        }
      } else {
        await _releaseLink();
        if (busy) return;
        error = 'Live readings paused. Tap Reconnect.';
      }
    }
    notifyListeners();
  }

  Snapshot? data;
  DateTime? updated;
  bool get busy => progress != null;
  bool get paired => device != null;
  late Future<String?> Function(List<String>) select;
  Future<String?> Function(List<DiscoveredScooter>)? selectScooter;

  void _stage(String? value) {
    progress = value;
    if (!_disposed) notifyListeners();
  }

  Future<void> _widget(bool? locked) async {
    if (!Platform.isAndroid || demo) return;
    try {
      await const MethodChannel('scooter/widget')
          .invokeMethod('update', locked);
    } catch (_) {
      /* optional shortcut */
    }
  }

  Future<void> start() async {
    if (!_prepared) {
      await _restorePreferences();
      if (_disposed) return;
      unawaited(refreshAppIcon());
      appearance.value = preferences.finish;
    }
    try {
      final profile = await vault.read();
      device = profile?.id;
      scooterMac = profile?.mac;
      scooterName = profile?.name;
      savedFormat = profile?.key.format;
    } catch (_) {
      error = 'Unable to read secure storage. Unlock your phone and reopen ScooterKey.';
    }
    if (_disposed) return;
    unawaited(notifications.setSurviveRecents(preferences.surviveRecents));
    loading = false;
    notifyListeners();
    if (paired && foreground) {
      if (preferences.autoConnectInBackground) {
        _userDisconnected = false;
        _armAutoConnectTimer(reset: true);
      }
      if (!_userDisconnected) await run();
    }
  }

  void background() {
    if (!foreground) return;
    foreground = false;
    _generation++;
    if (monitoring && !busy) {
      if (_warm != null) {
        // Switch to slower background poll cadence while keeping the link alive.
        _schedulePoll();
      } else if (_shouldKeepAlive) {
        _outOfRangeSince ??= _now();
        watchPhase = !_sessionLive && _autoConnectWanted
            ? WatchPhase.searching
            : WatchPhase.outOfRange;
        error = !_sessionLive && _autoConnectWanted
            ? 'Looking for your scooter in the background…'
            : 'Out of range. Reconnecting when nearby…';
        unawaited(_syncWatch(canStart: false));
        _scheduleReconnect();
      } else {
        _stopMonitoring();
      }
      return;
    }
    _pollTimer?.cancel();
    if (busy && _readDone != null) {
      if (_connectingForeground && monitoring && _shouldKeepAlive) {
        // Scooter was already found and background watch is active: let the
        // in-flight connect/auth/telemetry finish on this BLE link without
        // tearing it down and reconnecting from scratch.
        return;
      }
      // Keep an in-flight read's one scan, but gate GATT until we return.
      // Expiration invalidates this read even if cleanup overlaps resume().
      final token = _foregroundScan!;
      _readResume = Completer<void>();
      _backgroundRelease = Timer(_grace, () {
        token.cancel();
        _endGrace();
        if (!monitoring && _startingWatch == null) unawaited(_releaseLink());
      });
    } else if (busy && _warmMotorInFlight && !_motorGraceExpired) {
      // Allow an already-warm foreground-initiated motor gesture a short
      // capped grace window to complete pre-write checks and send setLocked
      // when the user immediately swipes Home.
      final token = _foregroundScan;
      _endMotorGrace();
      _motorGraceTimer = Timer(_motorBackgroundGrace, () {
        _motorGraceTimer = null;
        _motorGraceExpired = true;
        token?.cancel();
      });
    } else if (busy || _warm == null) {
      // A cold motor command or key setup must never resume after an app switch.
      _foregroundScan?.cancel();
      if (!monitoring && _startingWatch == null) unawaited(release());
    } else {
      // No motor operations or polling during a brief task switch. A longer
      // absence releases the scooter's single BLE slot to other clients.
      _backgroundRelease = Timer(_grace, () {
        if (!monitoring && _startingWatch == null) unawaited(release());
      });
    }
  }

  void resume() {
    foreground = true;
    _endGrace();
    _cancelReconnect();
    unawaited(refreshAppIcon());
    if (preferences.autoConnectInBackground && paired && !demo) {
      _userDisconnected = false;
      _outOfRangeSince = null;
      if (!_activelyCharging) {
        _armAutoConnectTimer(reset: true);
        unawaited(_syncWatch(canStart: true));
      }
    }
    if (_warm != null) _schedulePoll();
  }

  // Returning to the app checks the current session. Only a failed check
  // or an expired background timer should cause another scan.
  Future<void> checkOnResume() async {
    if (_disposed ||
        !foreground ||
        !paired ||
        _userDisconnected ||
        _forgetting) {
      return;
    }
    final generation = _generation;
    bool current() =>
        !_disposed &&
        !_userDisconnected &&
        !_forgetting &&
        foreground &&
        generation == _generation &&
        !busy;
    if (busy) {
      // A live read owns the next update. Only wait for an expired read.
      if (_foregroundScan?.cancelled != true || _readDone == null) return;
      await _readDone!.future;
      if (!current()) return;
    }
    if (_reconnecting != null) {
      _cancelReconnect();
      await _reconnecting;
      if (!current()) return;
    }
    if (_warm != null) {
      await _polling;
      if (!current()) return;
      _pollTimer?.cancel();
      await _startPoll(telemetry: false);
    }
    if (current() && _warm == null && !_userDisconnected) await run();
  }

  void _motorSound(bool locked) =>
      (locked ? preferences.motorSound.lock : preferences.motorSound.unlock)
          .play();

  Future<void> reconnect() => run(forceReconnect: true);
  bool readingStatus = false;
  bool verified = false;

  void preview() {
    if (busy || paired) return;
    demo = !demo;
    stats = demo
        ? const ChargeStats(
            charging: true,
            health: 98,
            cycles: 37,
            voltage: 51.8,
            current: 1.7,
            watts: 88.1,
          )
        : const ChargeStats();
    data = demo ? (locked: true, battery: 84, range: 38.2, total: 624.1) : null;
    error = null;
    updated = demo ? DateTime.now() : null;
    notifyListeners();
  }

  Future<void> forget() async {
    if (_forgetting || (busy && _readDone == null)) return;
    _forgetting = true;
    try {
      await release();
      await _readDone?.future;
      await _reconnecting;
      await vault.delete();
      device = null;
      scooterMac = null;
      scooterName = null;
      savedFormat = null;
      _alert = ChargeAlert();
      _userDisconnected = false;
      _parkExpired = false;
      _autoConnectExpired = false;
      _sessionLive = false;
      _outOfRangeSince = null;
      stats = const ChargeStats();
      data = null;
      updated = null;
      error = null;
      await _widget(null);
    } catch (_) {
      error = 'Could not erase the key. Unlock your phone and retry.';
    } finally {
      _forgetting = false;
    }
    if (!_disposed) notifyListeners();
  }

  Future<void> run({
    OwnerKey? setup,
    String? setupMac,
    String? setupName,
    bool? desired,
    bool forceReconnect = false,
  }) async {
    if (_disposed || _forgetting || busy || !foreground || loading) return;
    if (demo) {
      if (desired != null) {
        if (data?.locked != desired) _motorSound(desired);
        data = (locked: desired, battery: 84, range: 38.2, total: 624.1);
      }
      updated = DateTime.now();
      notifyListeners();
      return;
    }
    if (setup == null && !paired) return;
    _userDisconnected = false;
    _cancelReconnect();
    readingStatus = desired == null;
    verified = false;
    final generation = _generation;
    // Only a read of an already paired scooter can span a background event.
    // Key replacement and motor requests retain their original generation.
    final readOnly = desired == null && setup == null;
    final warmCandidate =
        desired != null &&
        setup == null &&
        !forceReconnect &&
        _warm != null &&
        device != null &&
        _reconnecting == null;
    final token = _foregroundScan = ScanToken();
    if (readOnly) _readDone = Completer<void>();
    _warmMotorInFlight = warmCandidate;
    _motorGraceExpired = false;
    _endMotorGrace();
    bool canKeepReadInBackground() =>
        readOnly &&
        _connectingForeground &&
        !token.cancelled &&
        !_disposed &&
        monitoring &&
        _shouldKeepAlive;
    bool active() =>
        !token.cancelled &&
        !_disposed &&
        foreground &&
        (readOnly || _generation == generation);
    bool canWriteMotor() =>
        active() ||
        (_warmMotorInFlight &&
            !_motorGraceExpired &&
            !token.cancelled &&
            !_disposed &&
            !_userDisconnected &&
            !_forgetting &&
            (foreground || _motorGraceTimer?.isActive == true));
    Future<bool> canContinue() async {
      if (canKeepReadInBackground()) return true;
      if (readOnly && !foreground) await _readResume?.future;
      return active() || canKeepReadInBackground();
    }

    Link? link;
    Session? warmSession;
    bool sent = false,
        reused = false,
        fetchStats = false,
        motorCompleted = false,
        prestartedWatch = false;
    final elapsed = Stopwatch()..start();
    bleTiming('begin ${desired == null ? 'refresh' : 'motor'}');
    error = null;
    try {
      _pollTimer?.cancel();
      if (desired != null) {
        _stage('Checking motor…');
        if (warmCandidate && !monitoring) {
          prestartedWatch = true;
          unawaited(_prestartWatchForMotor(desired));
        }
      } else if (readOnly &&
          preferences.autoConnectInBackground &&
          !_activelyCharging) {
        _stage('Checking connection…');
        _armAutoConnectTimer(
          reset: autoConnectUntil == null || _autoConnectExpired,
        );
        await _syncWatch(canStart: true);
        if (!await canContinue()) return;
      }
      if (_reconnecting != null) {
        _stage('Checking connection…');
        await _reconnecting;
        if (desired != null) {
          if (!canWriteMotor()) {
            if (token.cancelled && !_userDisconnected && !_forgetting) {
              throw const _BackgroundMotorCancelled();
            }
            return;
          }
        } else if (!await canContinue()) {
          return;
        }
        error = null;
      }
      if (_polling != null) {
        if (desired == null) _stage('Checking connection…');
        await _polling;
        if (desired != null) {
          if (!canWriteMotor()) {
            if (token.cancelled && !_userDisconnected && !_forgetting) {
              throw const _BackgroundMotorCancelled();
            }
            return;
          }
        } else if (!await canContinue()) {
          return;
        }
        error = null;
      }

      Future<({Session session, String id, String? mac})> openFresh() async {
        _stage('Looking for your scooter…');
        await _releaseLink(
          keepWatch: readOnly && monitoring && _shouldKeepAlive,
        );
        token.check();
        final profile = setup == null ? await vault.read() : null;
        final owner = setup ?? profile?.key;
        if (owner == null || !owner.valid) {
          throw Trouble(switch (owner?.format) {
            KeyFormat.plain => 'Check your 64-character BLE key.',
            _ => 'Check your owner key and PIN.',
          });
        }
        final targetMac = setup != null
            ? normalizeMac(setupMac)
            : (profile?.mac ?? normalizeMac(profile?.id));
        if (!await canContinue()) throw const ScanCancelled();
        bleTiming('scan');
        final found = await radio.findScooter(
          ScanRequest(
            token: token,
            expectedId: profile?.id,
            expectedMac: targetMac,
            selectScooter:
                selectScooter ??
                (candidates) => select([for (final c in candidates) c.id]),
            beforeStart: () async {
              if (!await canContinue()) throw const ScanCancelled();
              if (progress == 'Waiting for Bluetooth…') {
                _stage('Looking for your scooter…');
              }
            },
            onDelay: (_) {
              // Never queue a motor action for later execution.
              if (desired != null) {
                throw const Trouble(
                  'Bluetooth is busy. Wait a moment and try again.',
                );
              }
              _stage('Waiting for Bluetooth…');
            },
          ),
        );
        final foundId = found.id;
        final foundMac = found.mac ?? targetMac ?? normalizeMac(foundId);
        if (readOnly &&
            monitoring &&
            _shouldKeepAlive &&
            !token.cancelled &&
            (foreground || (!forceReconnect && _autoConnectWanted))) {
          _connectingForeground = true;
          _endGrace();
        }
        if (!await canContinue()) {
          throw const Trouble('Scan interrupted. Tap Reconnect.');
        }
        _stage('Connecting…');
        link = await radio.connect(foundId);
        if (!await canContinue()) {
          throw const Trouble('Connection interrupted.');
        }
        final openedSession = Session(link!);
        _stage('Verifying your key…');
        await openedSession.authenticate(owner);
        if (!await canContinue()) {
          throw const Trouble('Connection interrupted.');
        }
        bleTiming('authenticated ${elapsed.elapsedMilliseconds}ms');
        return (session: openedSession, id: foundId, mac: foundMac);
      }

      final cached = _warm;
      final canReuse =
          !forceReconnect && setup == null && cached != null && device != null;
      late Session session;
      late String id;
      String? resolvedMac;
      if (canReuse) {
        _warm = null;
        session = cached;
        warmSession = cached;
        id = device!;
        link = session.link;
        reused = true;
      } else {
        _warmMotorInFlight = false;
        _endMotorGrace();
        if (desired != null && !active()) {
          token.cancel();
          throw const ScanCancelled();
        }
        final fresh = await openFresh();
        session = fresh.session;
        id = fresh.id;
        resolvedMac = fresh.mac;
      }

      Future<void> executeOn(Session activeSession) async {
        _stage('Checking motor…');
        if (desired != null) {
          if (!reused && !monitoring && foreground) {
            prestartedWatch = true;
            unawaited(_prestartWatchForMotor(desired));
          }
          final locked = await applyLock(
            activeSession,
            desired,
            foreground: canWriteMotor,
            writing: () {
              sent = true;
              _endMotorGrace();
              _stage(desired ? 'Locking motor…' : 'Unlocking motor…');
            },
          );
          motorCompleted = true;
          data = (
            locked: locked,
            battery: data?.battery,
            range: data?.range,
            total: data?.total,
          );
          if (_startingWatch != null) await _startingWatch;
          if (token.cancelled && (_userDisconnected || _disposed)) return;
          final keepAfterWrite =
              !_disposed &&
              !_userDisconnected &&
              !_forgetting &&
              (foreground ||
                  (monitoring &&
                      !_outOfRangeExpired &&
                      ((locked && preferences.stayConnectedWhenLocked) ||
                          (!locked &&
                              preferences.autoConnectInBackground &&
                              !_activelyCharging) ||
                          (_autoConnectWanted && !_activelyCharging) ||
                          _chargeWatchWanted)));
          if (keepAfterWrite) {
            _warm = activeSession;
            link = null;
          }
        } else {
          final locked = await lockState(activeSession);
          if (!await canContinue()) return;
          if (setup != null) {
            final cleanName = (setupName != null && setupName.trim().isNotEmpty)
                ? setupName.trim()
                : null;
            await vault.save(
              Profile(id, setup, mac: resolvedMac, name: cleanName),
            );
            device = id;
            scooterMac = resolvedMac;
            scooterName = cleanName;
            savedFormat = setup.format;
          }
          if (!await canContinue()) return;
          if (setup != null) {
            _alert = ChargeAlert();
            data = null;
            stats = const ChargeStats();
          }
          // The motor is ready immediately. Yield the remaining reads to a tap.
          data = (
            locked: locked,
            battery: data?.battery,
            range: data?.range,
            total: data?.total,
          );
          _warm = activeSession;
          link = null;
          fetchStats = true;
        }
      }

      try {
        await executeOn(session);
      } catch (e) {
        // If a previously warm BLE link dropped before any write was sent,
        // transparently reconnect once and run the operation cleanly.
        if (reused &&
            !sent &&
            active() &&
            (e is TimeoutException ||
                e is PlatformException ||
                e is LinkLost)) {
          reused = false;
          warmSession = null;
          _warmMotorInFlight = false;
          _endMotorGrace();
          bleTiming('retry ${e.runtimeType} ${elapsed.elapsedMilliseconds}ms');
          try {
            await link?.close();
          } catch (_) {}
          link = null;
          final fresh = await openFresh();
          session = fresh.session;
          id = fresh.id;
          resolvedMac = fresh.mac;
          await executeOn(session);
        } else {
          rethrow;
        }
      }
      if (_disposed ||
          _userDisconnected ||
          (!active() &&
              !sent &&
              !motorCompleted &&
              !canKeepReadInBackground())) {
        return;
      }
      if (!reused && !_sessionLive) {
        stats = const ChargeStats();
        fetchStats = true;
      }
      verified = true;
      _sessionLive = true;
      _reconnectAttempts = 0;
      _outOfRangeSince = null;
      if (!reused) _parkExpired = false;
      if (sent) _motorSound(data!.locked);
      bleTiming('verified ${elapsed.elapsedMilliseconds}ms');
      updated = _now();
      await _widget(data!.locked);
      if (desired != null) {
        if (data!.locked) {
          _armParkTimerIfNeeded(reset: true);
        } else {
          _parkExpired = false;
          _clearParkTimer();
          if (preferences.autoConnectInBackground && !_activelyCharging) {
            _armAutoConnectTimer(reset: true);
          }
        }
        await _syncWatch(canStart: foreground && !_disposed);
        if (foreground) unawaited(HapticFeedback.mediumImpact());
      } else if (_warm != null) {
        await _syncWatch(canStart: foreground && !_disposed);
      }
    } catch (e) {
      if (_disposed || _userDisconnected || _forgetting) return;
      if (!sent && (token.cancelled || e is _BackgroundMotorCancelled)) {
        if (reused &&
            _warmMotorInFlight &&
            e is _BackgroundMotorCancelled &&
            warmSession != null &&
            identical(link, warmSession.link)) {
          _warm = warmSession;
          link = null;
        }
        if (!_shouldKeepAlive) _stopMonitoring();
        if (!readOnly) error = 'Action interrupted. Try again.';
        return;
      }
      if (!sent &&
          (readOnly ||
              (!foreground &&
                  (e is TimeoutException ||
                      e is PlatformException ||
                      e is LinkLost))) &&
          monitoring &&
          _shouldKeepAlive &&
          (_sessionLive || _autoConnectWanted)) {
        watchPhase = !_sessionLive && _autoConnectWanted
            ? WatchPhase.searching
            : WatchPhase.outOfRange;
        _outOfRangeSince ??= _now();
        error = !_sessionLive && _autoConnectWanted
            ? 'Looking for your scooter in the background…'
            : 'Out of range. Reconnecting when nearby…';
        await _syncWatch(canStart: foreground);
        if (!foreground) _scheduleReconnect();
      } else {
        error = sent
            ? 'Motor state unconfirmed. Check the scooter and reconnect before riding.'
            : switch (e) {
                Trouble t => t.message,
                TimeoutException _ =>
                  'No response. Close Xiaomi Home, stay nearby and retry.',
                PlatformException _ =>
                  'Check Bluetooth access and unlock your phone, then retry.',
                _ => 'Could not verify the connection. Close Xiaomi Home and retry.',
              };
        _stopMonitoring();
        _sessionLive = false;
        if (desired != null || paired) {
          stats = const ChargeStats();
          data = null;
          updated = null;
          await _widget(null);
        }
      }
    } finally {
      _warmMotorInFlight = false;
      _endMotorGrace();
      try {
        await link?.close();
      } finally {
        if (!_disposed && prestartedWatch) {
          if (!_shouldKeepAlive || _userDisconnected) {
            _stopMonitoring();
          } else if (!sent && !motorCompleted) {
            if (_startingWatch != null) await _startingWatch;
            if (!_disposed && monitoring) {
              await _syncWatch(canStart: false);
            }
          }
        }
        final keepInBg = canKeepReadInBackground();
        _foregroundScan = null;
        _connectingForeground = false;
        _readDone?.complete();
        _readDone = null;
        readingStatus = false;
        _stage(null);
        if (fetchStats &&
            ((foreground && !_disposed && !_userDisconnected) || keepInBg)) {
          await _startPoll(telemetry: true);
        } else if (_warm != null) {
          if (!foreground && !monitoring) {
            if (_backgroundRelease?.isActive != true) {
              _backgroundRelease = Timer(_grace, () {
                if (!monitoring && _startingWatch == null) {
                  unawaited(release());
                }
              });
            }
          } else {
            _schedulePoll(afterWrite: sent);
          }
        } else if (!foreground &&
            monitoring &&
            _shouldKeepAlive &&
            _reconnecting == null &&
            _reconnectTimer == null) {
          _outOfRangeSince ??= _now();
          watchPhase = !_sessionLive && _autoConnectWanted
              ? WatchPhase.searching
              : WatchPhase.outOfRange;
          await _syncWatch(canStart: false);
          _scheduleReconnect();
        }
      }
    }
  }
}
