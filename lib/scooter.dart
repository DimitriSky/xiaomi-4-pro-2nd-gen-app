import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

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
  final double divider;
  final Finish finish;
  final MotorSound motorSound;
  final bool glass, alerts, showBattery, lockLight, unlockLight;

  /// Latch controls: handle shape, the full-width Lock button and the logo.
  final bool wideLatch, fillUnlocked, frontWheelLogo, logoMotion;
  const Preferences({
    this.divider = 2,
    this.finish = Finish.night2,
    this.motorSound = MotorSound.metal,
    this.glass = true,
    this.alerts = true,
    this.showBattery = false,
    this.lockLight = true,
    this.unlockLight = true,
    this.wideLatch = false,
    this.fillUnlocked = false,
    this.frontWheelLogo = false,
    this.logoMotion = true,
  });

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
    'showBattery': showBattery,
    'lockLight': lockLight,
    'unlockLight': unlockLight,
    'wideLatch': wideLatch,
    'fillUnlocked': fillUnlocked,
    'frontWheelLogo': frontWheelLogo,
    'logoMotion': logoMotion,
  });
}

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
    throw const Trouble(
      'Action cancelled while the app was in the background.',
    );
  }
  writing();
  await session.setLocked(desired);
  if (await lockState(session) != desired) {
    throw const Trouble('Change not confirmed. Check the scooter and refresh.');
  }
  return desired;
}

class Dashboard extends ChangeNotifier {
  Dashboard({Radio? radio, Vault? vault, ChargeNotifications? notifications})
    : radio = radio ?? Radio(),
      notifications = notifications ?? ChargeNotifications(),
      vault = vault ?? Vault();
  final ChargeNotifications notifications;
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
    final loaded = await _load(preferences.finish);
    if (_disposed) {
      loaded?.dispose();
      return;
    }
    _prepared = true;
    _assets = loaded;
    appearance.value = preferences.finish;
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
    _assets?.dispose();
    appearance.dispose();
    super.dispose();
  }

  ChargeStats stats = const ChargeStats();
  ChargeAlert _alert = ChargeAlert();
  bool get chargeReached => preferences.alerts && _alert.reached;
  bool monitoring = false;
  double? get range =>
      data?.range == null ? null : data!.range! / preferences.divider;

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
      try {
        if (_disposed || finish != _requested) return;
        await vault.savePreferences(value);
        if (_disposed || finish != _requested) return;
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
      if (!demo) await _checkAlert();
      if (!_disposed) notifyListeners();
    });
    _saving = write.catchError((Object _) {});
    return write;
  }

  Future<void> _checkAlert() async {
    final level = data?.battery;
    final charging = stats.charging;
    if (preferences.alerts && _alert.observe(charging, level)) {
      unawaited(notifications.alert(level!));
    }
    if (!preferences.alerts ||
        charging != true ||
        level == null ||
        level >= ChargeAlert.threshold ||
        _warm == null) {
      _stopMonitoring();
    } else if (foreground && !monitoring) {
      final session = _warm;
      final started = await notifications.start();
      if (started && (_warm != session || !preferences.alerts)) {
        await notifications.stop();
      } else {
        monitoring = started;
      }
    }
  }

  void _stopMonitoring() {
    if (monitoring) unawaited(notifications.stop());
    monitoring = false;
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

  void _endGrace() {
    _backgroundRelease?.cancel();
    _readResume?.complete();
    _readResume = null;
  }

  Future<void>? _polling;
  Future<void> _closing = Future.value();
  Future<void> release() {
    _endGrace();
    _pollTimer?.cancel();
    _stopMonitoring();
    final previous = _warm;
    _warm = null;
    if (previous != null) _closing = previous.link.close();
    return _closing;
  }

  int _pulses = 0;
  // An idle GATT connection can outlive the scooter's SPEC session.
  // Read one small property between telemetry rounds so it stays responsive.
  void _schedulePoll({bool afterWrite = false}) {
    _pollTimer?.cancel();
    if (_warm == null || (!foreground && !monitoring)) return;
    _pollTimer = Timer(
      afterWrite
          ? const Duration(milliseconds: 350)
          : const Duration(seconds: 3),
      () async {
        if (busy || _warm == null) return;
        await _startPoll(telemetry: !afterWrite && ++_pulses >= 4);
      },
    );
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
        updated = DateTime.now();
        if (previous.locked != locked) {
          data = (
            locked: locked,
            battery: previous.battery,
            range: previous.range,
            total: previous.total,
          );
          unawaited(_widget(locked));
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
      if (foreground) radio.boost(session.link);
      await _checkAlert();
      if (!foreground && !monitoring && _backgroundRelease?.isActive != true) {
        await release();
      }
    } catch (_) {
      if (session != _warm) return;
      await release();
      if (busy) return;
      error = 'Live readings paused. Tap Reconnect.';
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
    notifyListeners();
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
    loading = false;
    notifyListeners();
    if (paired && foreground) await run();
  }

  void background() {
    if (!foreground) return;
    foreground = false;
    _generation++;
    if (monitoring && !busy) return;
    _pollTimer?.cancel();
    if (busy || _warm == null) {
      unawaited(release());
      if (busy && readingStatus && paired) {
        // Hold a discovery result across a short app switch. Never start
        // the next Bluetooth operation while the dashboard is hidden.
        _readResume = Completer<void>();
        _backgroundRelease = Timer(_grace, _endGrace);
      }
    } else {
      // No motor operations or polling during a brief task switch. A longer
      // absence releases the scooter's single BLE slot to other clients.
      _backgroundRelease = Timer(_grace, release);
    }
  }

  void resume() {
    foreground = true;
    _endGrace();
  }

  // Returning to the app checks the current session. Only a failed check
  // or an expired background timer should cause another scan.
  Future<void> checkOnResume() async {
    if (busy || !foreground || !paired) return;
    final generation = _generation;
    bool current() => foreground && generation == _generation && !busy;
    if (_warm != null) {
      await _polling;
      if (!current()) return;
      _pollTimer?.cancel();
      await _startPoll(telemetry: false);
    }
    if (current() && _warm == null) await run();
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
    if (busy) return;
    try {
      await release();
      await vault.delete();
      device = null;
      scooterMac = null;
      scooterName = null;
      savedFormat = null;
      _alert = ChargeAlert();
      stats = const ChargeStats();
      data = null;
      updated = null;
      error = null;
      await _widget(null);
    } catch (_) {
      error = 'Could not erase the key. Unlock your phone and retry.';
    }
    notifyListeners();
  }

  Future<void> run({
    OwnerKey? setup,
    String? setupMac,
    String? setupName,
    bool? desired,
    bool forceReconnect = false,
  }) async {
    if (busy || !foreground || loading) return;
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
    readingStatus = desired == null;
    verified = false;
    final generation = _generation;
    // Only a read of an already paired scooter can span a background event.
    // Key replacement and motor requests retain their original generation.
    final readOnly = desired == null && setup == null;
    bool active() => foreground && (readOnly || _generation == generation);
    Future<bool> canContinue() async {
      if (readOnly && !foreground) await _readResume?.future;
      return active();
    }

    Link? link;
    bool sent = false, fetchStats = false;
    final elapsed = Stopwatch()..start();
    bleTiming('begin ${desired == null ? 'refresh' : 'motor'}');
    error = null;
    try {
      _pollTimer?.cancel();
      if (_polling != null) {
        _stage('Checking connection…');
        await _polling;
        if (!await canContinue()) return;
        error = null;
      }

      Future<({Session session, String id, String? mac})> openFresh() async {
        _stage('Looking for your scooter…');
        await release();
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
        String foundId;
        String? foundMac;
        if (!await canContinue()) {
          throw const Trouble('Connection interrupted.');
        }
        bleTiming('scan');
        radio
          ..targetMac = targetMac
          ..lastDiscovered = null
          ..selectDiscovered = selectScooter;
        try {
          foundId = await radio.find(profile?.id, select);
          foundMac =
              radio.lastDiscovered?.mac ?? targetMac ?? normalizeMac(foundId);
        } finally {
          radio.targetMac = null;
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
      var reused = false;
      if (canReuse) {
        _warm = null;
        session = cached;
        id = device!;
        link = session.link;
        reused = true;
      } else {
        final fresh = await openFresh();
        session = fresh.session;
        id = fresh.id;
        resolvedMac = fresh.mac;
      }

      Future<void> executeOn(Session activeSession) async {
        _stage('Checking motor…');
        if (desired != null) {
          final locked = await applyLock(
            activeSession,
            desired,
            foreground: active,
            writing: () {
              sent = true;
              _stage(desired ? 'Locking motor…' : 'Unlocking motor…');
            },
          );
          if (active()) {
            _warm = activeSession;
            link = null;
          }
          data = (
            locked: locked,
            battery: data?.battery,
            range: data?.range,
            total: data?.total,
          );
        } else {
          final locked = await lockState(activeSession);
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
      if (!active() && !sent) return;
      verified = true;
      if (sent && active()) _motorSound(data!.locked);
      bleTiming('verified ${elapsed.elapsedMilliseconds}ms');
      updated = DateTime.now();
      await _widget(data!.locked);
      if (desired != null) unawaited(HapticFeedback.mediumImpact());
    } catch (e) {
      error = sent
          ? 'Motor state unconfirmed. Check the scooter and reconnect before riding.'
          : switch (e) {
              Trouble t => t.message,
              TimeoutException _ =>
                'No response. Close Xiaomi Home, stay nearby and retry.',
              PlatformException _ =>
                'Check Bluetooth access and unlock your phone, then retry.',
              _ =>
                'Could not verify the connection. Close Xiaomi Home and retry.',
            };
      _stopMonitoring();
      if (desired != null || paired) {
        stats = const ChargeStats();
        data = null;
        updated = null;
        await _widget(null);
      }
    } finally {
      try {
        await link?.close();
      } finally {
        readingStatus = false;
        _stage(null);
        if (fetchStats && active()) {
          await _startPoll(telemetry: true);
        } else {
          _schedulePoll(afterWrite: sent);
        }
      }
    }
  }
}
