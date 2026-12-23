import 'dart:async';
import 'dart:collection';
import 'dart:io';
import 'dart:typed_data';

import 'package:device_info_plus/device_info_plus.dart';
import 'package:flutter/services.dart' show EventChannel;
import 'package:flutter_reactive_ble/flutter_reactive_ble.dart';
import 'package:permission_handler/permission_handler.dart';

import 'protocol.dart';

const scooterProductId = 0x403d;
final _service = Uuid.parse('fe95').expanded;
final _versionCharUuid = Uuid([0, 0x04]).expanded;

bool matchesModel(Map<Uuid, List<int>> data) => data.entries.any(
  (e) =>
      e.key.expanded == _service &&
      e.value.length >= 4 &&
      word(e.value, 2) == scooterProductId,
);

/// Normalizes a 6-byte Bluetooth MAC address (`AA:BB:CC:DD:EE:FF` or 12 hex
/// digits) to uppercase colon-separated form. Returns `null` if [raw] is not a
/// valid MAC (for example an iOS CoreBluetooth UUID).
String? normalizeMac(String? raw) {
  if (raw == null) return null;
  final stripped = raw.trim().replaceAll(RegExp(r'[:\-\s]'), '');
  if (!RegExp(r'^[0-9a-fA-F]{12}$').hasMatch(stripped)) return null;
  final up = stripped.toUpperCase();
  return [for (var i = 0; i < 12; i += 2) up.substring(i, i + 2)].join(':');
}

/// Extracts the scooter's hardware BLE MAC from MiBeacon `FE95` service data
/// when the `MAC_INCLUDE` bit (`0x0010`) is set. Works identically on Android
/// and iOS (where CoreBluetooth hides peripheral MACs at the OS API layer).
String? extractMiBeaconMac(Map<Uuid, List<int>> data) {
  for (final e in data.entries) {
    if (e.key.expanded != _service) continue;
    final sd = e.value;
    if (sd.length < 11 || word(sd, 2) != scooterProductId) continue;
    final frameCtrl = word(sd, 0);
    if ((frameCtrl & 0x0010) == 0) continue;
    return [
      for (var i = 10; i >= 5; i--)
        sd[i].toRadixString(16).padLeft(2, '0').toUpperCase(),
    ].join(':');
  }
  return null;
}

String maskIdentifier(String value) {
  final mac = normalizeMac(value);
  if (mac != null) {
    return '••:••:••:${mac.substring(9)}';
  }
  final clean = value.trim();
  if (clean.length <= 6) return clean;
  return '…${clean.substring(clean.length - 6)}';
}

class DiscoveredScooter {
  final String id;
  final String? mac;
  final String name;
  final int rssi;

  const DiscoveredScooter({
    required this.id,
    this.mac,
    this.name = '',
    this.rssi = -100,
  });

  String get displayTitle => mac != null
      ? '4 Pro (2nd Gen) · ${maskIdentifier(mac!)}'
      : '4 Pro (2nd Gen) · ${maskIdentifier(id)}';

  String get signalLabel {
    if (rssi >= -60) return 'Strong signal ($rssi dBm)';
    if (rssi >= -78) return 'Nearby ($rssi dBm)';
    return 'Weak signal ($rssi dBm)';
  }
}

/// A search belongs to one dashboard operation, including permission checks,
/// quota waits and delivery of the result. Cancellation never crosses owners.
class ScanToken {
  final _signal = Completer<void>();
  bool get cancelled => _signal.isCompleted;
  Future<void> get onCancel => _signal.future;

  void cancel() {
    if (!cancelled) _signal.complete();
  }

  void check() {
    if (cancelled) throw const ScanCancelled();
  }

  Future<T> untilCancelled<T>(Future<T> work) =>
      Future.any([work, onCancel.then<T>((_) => throw const ScanCancelled())]);
}

class ScanCancelled implements Exception {
  const ScanCancelled();
}

class ScanRequest {
  const ScanRequest({
    required this.token,
    this.expectedId,
    this.expectedMac,
    this.background = false,
    this.selectScooter,
    this.beforeStart,
    this.onDelay,
  });

  final ScanToken token;
  final String? expectedId, expectedMac;
  final bool background;
  final Future<String?> Function(List<DiscoveredScooter>)? selectScooter;
  final Future<void> Function()? beforeStart;
  final void Function(Duration)? onDelay;
}

/// Limit app-initiated Android starts across reconnects. Keep one slot for
/// the dashboard and leave a small margin for platform scheduling jitter.
class ScanBudget {
  ScanBudget(this._now);
  final Duration Function() _now;
  final _starts = Queue<Duration>();
  static const _window = Duration(seconds: 31);

  Duration reserve({required bool background}) {
    final now = _now();
    while (_starts.isNotEmpty && now - _starts.first >= _window) {
      _starts.removeFirst();
    }
    final limit = background ? 4 : 5;
    if (_starts.length >= limit) {
      return _starts.elementAt(_starts.length - limit) + _window - now;
    }
    _starts.add(now);
    return Duration.zero;
  }
}

class Radio {
  static final _clock = Stopwatch()..start();
  static final _androidBudget = ScanBudget(() => _clock.elapsed);
  static const _backgroundChannel = EventChannel('scooter/backgroundScan');
  final ScanBudget? _budget;
  Radio({ScanBudget? budget})
    : _budget = budget ?? (Platform.isAndroid ? _androidBudget : null);

  late final FlutterReactiveBle _ble = FlutterReactiveBle();
  bool _legacy = false;

  Future<void> prepareScan({required bool background}) =>
      background ? _checkReadySilent() : _prepare();

  Stream<DiscoveredDevice> scanDevices({required bool background}) {
    if (background && Platform.isAndroid) {
      // MiBeacon advertises FE95 in service *data*, not necessarily in the
      // service UUID list supported by flutter_reactive_ble's withServices.
      return _backgroundChannel.receiveBroadcastStream().map((event) {
        final packet = event as Map;
        return DiscoveredDevice(
          id: packet['id'] as String,
          rssi: packet['rssi'] as int,
          name: '',
          serviceData: {_service: packet['data'] as Uint8List},
          serviceUuids: const [],
          manufacturerData: Uint8List(0),
        );
      });
    }
    return _ble.scanForDevices(
      withServices: const [],
      scanMode: background ? ScanMode.balanced : ScanMode.lowLatency,
      requireLocationServicesEnabled: _legacy,
    );
  }

  Future<void> _checkReadySilent() async {
    if (Platform.isAndroid) {
      _legacy = (await DeviceInfoPlugin().androidInfo).version.sdkInt < 31;
      final permissions = _legacy
          ? [Permission.locationWhenInUse]
          : [Permission.bluetoothScan, Permission.bluetoothConnect];
      for (final p in permissions) {
        if (await p.isGranted != true) {
          throw const Trouble('Bluetooth permission missing.');
        }
      }
    }
    final status = await _ble.statusStream
        .firstWhere((s) => s != BleStatus.unknown)
        .timeout(const Duration(seconds: 6));
    if (status != BleStatus.ready &&
        !(status == BleStatus.locationServicesDisabled && !_legacy)) {
      throw const Trouble('Bluetooth is unavailable.');
    }
  }

  Future<void> _prepare() async {
    if (Platform.isAndroid) {
      _legacy = (await DeviceInfoPlugin().androidInfo).version.sdkInt < 31;
      final permissions = _legacy
          ? [Permission.locationWhenInUse]
          : [Permission.bluetoothScan, Permission.bluetoothConnect];
      final status = await permissions.request();
      if (permissions.any((p) => status[p]?.isGranted != true)) {
        throw Trouble(
          _legacy
              ? 'Allow Location in Settings for Bluetooth scans on this Android version.'
              : 'Allow Nearby devices in Settings and try again.',
        );
      }
    }
    final status = await _ble.statusStream
        .firstWhere((s) => s != BleStatus.unknown)
        .timeout(
          const Duration(seconds: 10),
          onTimeout: () =>
              throw const Trouble('Bluetooth is not ready. Try again.'),
        );
    switch (status) {
      case BleStatus.ready:
        return;
      case BleStatus.locationServicesDisabled:
        if (!_legacy) return;
        throw const Trouble(
          'Turn on Location for Bluetooth discovery on this Android version.',
        );
      case BleStatus.unauthorized:
        throw const Trouble(
          'Allow Bluetooth access in Settings and try again.',
        );
      case BleStatus.poweredOff:
        throw const Trouble('Turn on Bluetooth and try again.');
      default:
        throw const Trouble('Bluetooth LE is unavailable.');
    }
  }

  Future<void> _waitForSlot(ScanRequest request) async {
    final token = request.token;
    while (true) {
      token.check();
      await request.beforeStart?.call();
      token.check();
      final wait = _budget?.reserve(background: request.background);
      if (wait == null || wait == Duration.zero) return;
      bleTiming('scan deferred ${wait.inMilliseconds}ms');
      request.onDelay?.call(wait);
      final ready = Completer<void>();
      final timer = Timer(wait, ready.complete);
      try {
        await token.untilCancelled(ready.future);
      } finally {
        timer.cancel();
      }
    }
  }

  /// Only a matching saved target can finish a background search.
  Future<DiscoveredScooter> findScooter(ScanRequest request) async {
    final token = request.token;
    final background = request.background;
    final targetId = request.expectedId?.isNotEmpty == true
        ? request.expectedId
        : null;
    final targetMac =
        normalizeMac(request.expectedMac) ?? normalizeMac(targetId);
    final hasTarget = targetId != null || targetMac != null;
    if (background && !hasTarget) {
      throw const Trouble('No target scooter saved.');
    }
    final finished = Completer<void>();
    final found = <String, DiscoveredScooter>{};
    final elapsed = Stopwatch()..start();
    int packets = 0, models = 0, matches = 0;
    var outcome = 'unavailable';
    Timer? grace;
    StreamSubscription<DiscoveredDevice>? sub;
    void finish() {
      if (!finished.isCompleted) finished.complete();
    }

    try {
      token.check();
      await token.untilCancelled(prepareScan(background: background));
      await _waitForSlot(request);
      token.check();
      outcome = 'failed';
      sub = scanDevices(background: background).listen(
        (d) {
          if (finished.isCompleted || token.cancelled) return;
          packets++;
          if (!matchesModel(d.serviceData)) return;
          models++;
          final beaconMac =
              extractMiBeaconMac(d.serviceData) ?? normalizeMac(d.id);
          if (hasTarget &&
              d.id != targetId &&
              (targetMac == null || beaconMac != targetMac)) {
            return;
          }
          matches++;
          final prev = found[d.id];
          found[d.id] = DiscoveredScooter(
            id: d.id,
            mac: beaconMac ?? prev?.mac,
            name: d.name.isNotEmpty ? d.name : (prev?.name ?? ''),
            rssi: prev == null || d.rssi > prev.rssi ? d.rssi : prev.rssi,
          );
          if (hasTarget) {
            finish();
          } else {
            grace ??= Timer(const Duration(milliseconds: 2200), finish);
          }
        },
        onError: (Object _) {
          if (!finished.isCompleted) {
            finished.completeError(
              const Trouble(
                'Scan failed. Check Bluetooth access or wait a moment before retrying.',
              ),
            );
          }
        },
        onDone: finish,
      );
      token.onCancel.then((_) => finish());
      await finished.future.timeout(
        Duration(seconds: background ? 10 : 12),
        onTimeout: () {
          outcome = 'timeout';
          finish();
        },
      );
      token.check();
      if (found.isNotEmpty) {
        outcome = 'found';
      } else if (outcome != 'timeout') {
        throw const Trouble(
          'Bluetooth scan stopped. Check Bluetooth and retry.',
        );
      }
    } finally {
      grace?.cancel();
      await sub?.cancel();
      bleTiming(
        'scan ${background ? "background" : "foreground"} '
        '${token.cancelled ? "cancelled" : outcome} ${elapsed.elapsedMilliseconds}ms '
        'packets=$packets models=$models matches=$matches',
      );
    }
    token.check();
    if (found.isEmpty) {
      if (packets == 0) {
        throw const Trouble(
          'No Bluetooth signals received. Check Bluetooth and retry.',
        );
      }
      if (models > 0 && hasTarget) {
        throw const Trouble(
          'Only other scooters detected. Move closer to your scooter and retry.',
        );
      }
      throw const Trouble(
        'Scooter not found. Power it on, close Xiaomi Home and move closer.',
      );
    }
    if (found.length == 1) return found.values.single;
    final ordered = found.values.toList()
      ..sort((a, b) => b.rssi.compareTo(a.rssi));
    final select = request.selectScooter;
    if (select == null) throw const Trouble('Multiple scooters nearby.');
    final selectedId = await token.untilCancelled(select(ordered));
    token.check();
    final chosen = selectedId == null ? null : found[selectedId];
    if (chosen == null) throw const Trouble('No scooter selected.');
    return chosen;
  }

  // RxAndroidBle queues GATT writes for two seconds during this request.
  // Run it once in the idle window after the first telemetry batch.
  void boost(Link link) {
    if (link is! _Gatt) return;
    final request = link._boost;
    link._boost = null;
    if (request != null) unawaited(request());
  }

  Future<Link> connect(String id) async {
    final link = _Gatt();
    try {
      await link.open(_ble, id);
      return link;
    } catch (_) {
      await link.close();
      rethrow;
    }
  }
}

class _Gatt implements Link {
  final _chars = <int, Characteristic>{};
  final _queues = <int, Queue<List<int>>>{};
  final _subs = <StreamSubscription<List<int>>>[];
  StreamSubscription<ConnectionStateUpdate>? _connection;
  Future<void> _writeQueue = Future<void>.value();
  bool _offline = false;
  Completer<void>? _waiting;
  final _inbox = SpecInbox();
  Future<void> Function()? _boost;
  static const _lost = LinkLost();

  void _wake() {
    _waiting?.complete();
    _waiting = null;
  }

  void _disconnect() {
    _offline = true;
    _wake();
  }

  Future<void> open(FlutterReactiveBle ble, String id) async {
    final connected = Completer<void>();
    void lost() {
      _disconnect();
      if (!connected.isCompleted) connected.completeError(_lost);
    }

    _connection = ble
        .connectToDevice(id: id, connectionTimeout: const Duration(seconds: 8))
        .listen(
          (s) {
            if (s.connectionState == DeviceConnectionState.connected &&
                !connected.isCompleted) {
              connected.complete();
            }
            if (s.connectionState == DeviceConnectionState.disconnected) lost();
          },
          onError: (Object _) => lost(),
          onDone: lost,
        );
    await connected.future.timeout(const Duration(seconds: 10));
    if (Platform.isAndroid) {
      try {
        await ble
            .requestMtu(deviceId: id, mtu: 247)
            .timeout(const Duration(seconds: 4));
      } catch (_) {
        /* Fallback to default ATT MTU; protocol frames remain compatible. */
      }
    }
    await ble.discoverAllServices(id).timeout(const Duration(seconds: 8));
    final services = await ble
        .getDiscoveredServices(id)
        .timeout(const Duration(seconds: 6));
    Characteristic? versionChar;
    for (final service in services.where((s) => s.id.expanded == _service)) {
      for (final c in service.characteristics) {
        if (c.id.expanded == _versionCharUuid && c.isReadable) {
          versionChar = c;
        }
        for (final ch in [
          Session.control,
          Session.login,
          Session.tx,
          Session.rx,
          Session.mcu,
        ]) {
          if (c.id.expanded != Uuid([0, ch]).expanded) continue;
          _chars[ch] = c;
        }
      }
    }
    require(_chars.length == 5);

    // Subscribe sequentially so Android GATT CCCD descriptor writes enter the
    // native operation queue in deterministic order without overlapping.
    for (final ch in [
      Session.control,
      Session.login,
      Session.tx,
      Session.rx,
      Session.mcu,
    ]) {
      final c = _chars[ch]!;
      if (!c.isNotifiable && !c.isIndicatable) continue;
      _subs.add(
        c.subscribe().listen((data) {
          if (_offline) return;
          // Both SPEC characteristics may carry replies. ACK on the source.
          final key = ch == Session.tx ? Session.rx : ch;
          List<int>? value = data;
          if (key == Session.rx) {
            try {
              value = _inbox.accept(data, (ack) {
                unawaited(
                  send(ch, ack).catchError((Object _) => _disconnect()),
                );
              });
            } on Trouble {
              _disconnect();
              return;
            }
            if (value == null) return;
          }
          final queue = _queues.putIfAbsent(key, Queue.new);
          if (queue.length >= 64) {
            _disconnect();
            return;
          }
          queue.add(value);
          _wake();
        }, onError: (Object _) => _disconnect()),
      );
      await Future<void>.delayed(const Duration(milliseconds: 25));
      if (_offline) throw _lost;
    }

    // Performing a read on the unauthenticated FE95 version characteristic
    // acts as a FIFO barrier behind all queued CCCD descriptor writes on
    // Android/RxAndroidBle, ensuring notifications are ready before 0xA4.
    if (versionChar != null) {
      try {
        await versionChar.read().timeout(const Duration(seconds: 3));
      } catch (_) {
        /* Some firmware revisions omit or restrict 0x0004; settle delay covers it. */
      }
    }
    if (Platform.isAndroid) {
      _boost = () => ble
          .requestConnectionPriority(
            deviceId: id,
            priority: ConnectionPriority.highPerformance,
          )
          .catchError((Object _) {});
    }
    await Future<void>.delayed(const Duration(milliseconds: 400));
    if (_offline) throw _lost;
  }

  @override
  Future<void> send(int channel, List<int> frame) {
    if (_offline) return Future<void>.error(_lost);
    final c = _chars[channel]!;
    if (!c.isWritableWithoutResponse && !c.isWritableWithResponse) {
      return Future<void>.error(
        const Trouble('Unexpected reply. Check the scooter model and retry.'),
      );
    }
    final completer = Completer<void>();
    _writeQueue = _writeQueue.then((_) async {
      if (_offline) {
        completer.completeError(_lost);
        return;
      }
      try {
        await c
            .write(frame, withResponse: !c.isWritableWithoutResponse)
            .timeout(const Duration(seconds: 4));
        completer.complete();
      } catch (e, st) {
        completer.completeError(e, st);
      }
    });
    return completer.future;
  }

  @override
  Future<List<int>> receive(int channel, Duration timeout) async {
    final timer = Stopwatch()..start();
    while (!_offline) {
      final queue = _queues[channel];
      if (queue != null && queue.isNotEmpty) {
        return queue.removeFirst();
      }
      final remaining = timeout - timer.elapsed;
      if (remaining <= Duration.zero) {
        throw TimeoutException('Timed out waiting on BLE channel');
      }
      final wait = _waiting = Completer<void>();
      try {
        await wait.future.timeout(remaining);
      } finally {
        if (identical(_waiting, wait)) _waiting = null;
      }
    }
    throw _lost;
  }

  @override
  void drain(int channel) {
    if (channel == Session.rx && _queues[channel]?.isNotEmpty == true) {
      bleTiming('unsolicited ${_queues[channel]?.length}');
    }
    _queues[channel]?.clear();
  }

  @override
  Future<void> close() async {
    _disconnect();
    Future<void> cancel(StreamSubscription<dynamic> s) async {
      try {
        await s.cancel().timeout(const Duration(seconds: 2));
      } catch (_) {
        /* best-effort cleanup on link loss */
      }
    }

    await Future.wait(_subs.map(cancel));
    _subs.clear();
    if (_connection != null) {
      await cancel(_connection!);
      _connection = null;
    }
    _queues.clear();
  }
}
