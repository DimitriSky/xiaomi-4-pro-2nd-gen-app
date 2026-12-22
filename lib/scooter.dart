import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import 'bluetooth.dart';
import 'protocol.dart';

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

  Future<void> delete() => _store.delete(key: _entry);
}

typedef Snapshot = ({bool locked, int? battery, double? range, double? total});
double? distance(List<int>? v) {
  if (v == null || v.length != 4) return null;
  final km = ByteData.sublistView(bytes(v)).getFloat32(0, Endian.little) / 100;
  return km.isFinite && km >= 0 ? km : null;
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
      'Unable to confirm idle. Park the scooter and refresh before trying again.',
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
  Dashboard({Radio? radio, Vault? vault})
    : radio = radio ?? Radio(),
      vault = vault ?? Vault();
  final Radio radio;
  final Vault vault;
  String? device, scooterMac, scooterName, progress, error;
  KeyFormat? savedFormat;
  bool loading = true, demo = false, foreground = true;
  int _generation = 0;
  // Keep only a short, foreground-only session after a status read. The next
  // tap can check the motor immediately without a second scan and login.
  Session? _warm;
  Timer? _expiry;
  Future<void> _closing = Future.value();
  Future<void> release() {
    _expiry?.cancel();
    final previous = _warm;
    _warm = null;
    if (previous != null) _closing = previous.link.close();
    return _closing;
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
    foreground = false;
    _generation++;
    unawaited(release());
  }

  void preview() {
    if (busy || paired) return;
    demo = !demo;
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
  }) async {
    if (busy || !foreground || loading) return;
    if (demo) {
      if (desired != null) {
        data = (locked: desired, battery: 84, range: 38.2, total: 624.1);
      }
      updated = DateTime.now();
      notifyListeners();
      return;
    }
    if (setup == null && !paired) return;
    final generation = _generation;
    bool active() => foreground && _generation == generation;
    Link? link;
    bool sent = false;
    error = null;
    _stage('Looking for your scooter…');
    try {
      _expiry?.cancel();
      final cached = _warm;
      late final Session session;
      late final String id;
      String? resolvedMac;
      if (desired != null &&
          setup == null &&
          cached != null &&
          device != null) {
        _warm = null;
        session = cached;
        id = device!;
        link = session.link;
      } else {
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
        radio
          ..targetMac = targetMac
          ..lastDiscovered = null
          ..selectDiscovered = selectScooter;
        try {
          id = await radio.find(setup != null ? null : profile?.id, select);
          resolvedMac =
              radio.lastDiscovered?.mac ?? targetMac ?? normalizeMac(id);
        } finally {
          radio.targetMac = null;
        }
        if (!active()) {
          throw const Trouble('Scan interrupted. Tap refresh to reconnect.');
        }
        _stage('Connecting…');
        link = await radio.connect(id);
        session = Session(link);
        _stage('Verifying your key…');
        await session.authenticate(owner);
      }
      _stage('Checking motor…');
      if (desired != null) {
        final locked = await applyLock(
          session,
          desired,
          foreground: active,
          writing: () {
            sent = true;
            _stage(desired ? 'Locking motor…' : 'Unlocking motor…');
          },
        );
        data = (
          locked: locked,
          battery: data?.battery,
          range: data?.range,
          total: data?.total,
        );
      } else {
        final locked = await lockState(session);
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
        _stage('Reading battery & range…');
        List<int>? battery;
        double? range, total;
        try {
          battery = await session.read(Field.battery);
          range = distance(await session.read(Field.range));
          total = distance(await session.read(Field.total));
          if (active()) {
            _warm = session;
            link = null;
            _expiry = Timer(const Duration(seconds: 20), release);
          }
        } catch (_) {
          // A missing optional reading does not invalidate the motor read.
          error = 'Some telemetry is unavailable. Motor status was verified.';
        }
        data = (
          locked: locked,
          battery: battery?.length == 1 && battery!.first <= 100
              ? battery.first
              : null,
          range: range,
          total: total,
        );
      }
      updated = DateTime.now();
      await _widget(data!.locked);
      if (desired != null) unawaited(HapticFeedback.mediumImpact());
    } catch (e) {
      error = sent
          ? 'Motor state unconfirmed. Check the scooter and refresh before riding.'
          : switch (e) {
              Trouble t => t.message,
              TimeoutException _ =>
                'No response. Close Xiaomi Home, stay nearby and retry.',
              PlatformException _ =>
                'Check Bluetooth access and unlock your phone, then retry.',
              _ =>
                'Could not verify the connection. Close Xiaomi Home and retry.',
            };
      if (desired != null || paired) {
        data = null;
        updated = null;
        await _widget(null);
      }
    } finally {
      try {
        await link?.close();
      } finally {
        _stage(null);
      }
    }
  }
}
