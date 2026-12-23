import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_reactive_ble/flutter_reactive_ble.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:scooter_key/bluetooth.dart';
import 'package:scooter_key/protocol.dart';
import 'package:scooter_key/scooter.dart';

import 'bg_watch_test.dart' show WatchTestNotifications;
import 'session_test.dart' show MemoryVault, Peripheral, fixtureOwner;

const target = 'local-test-1234';
const tick = Duration(milliseconds: 100);

DiscoveredDevice beacon({String id = target, bool compatible = true}) =>
    DiscoveredDevice(
      id: id,
      name: '',
      serviceData: {
        Uuid.parse('fe95'): Uint8List.fromList([
          0,
          0,
          0x3d,
          compatible ? 0x40 : 0,
        ]),
      },
      manufacturerData: Uint8List(0),
      rssi: -55,
      serviceUuids: const [],
    );

// Exercise Radio.findScooter itself. Only the platform boundary is faked.
class StreamRadio extends Radio {
  StreamRadio({super.budget});
  final scans = <bool>[];
  final links = <Peripheral>[];
  final streams = <StreamController<DiscoveredDevice>>[];
  int stops = 0;
  Completer<void>? preparation, teardown;
  int get writes => links.fold(0, (total, link) => total + link.writes);

  @override
  Future<void> prepareScan({required bool background}) async {
    await preparation?.future;
  }

  @override
  Stream<DiscoveredDevice> scanDevices({required bool background}) {
    scans.add(background);
    final stream = StreamController<DiscoveredDevice>(
      onCancel: () async {
        stops++;
        await teardown?.future;
      },
    );
    streams.add(stream);
    return stream.stream;
  }

  @override
  Future<Link> connect(String id) async {
    expectSync(id, target);
    final link = Peripheral()
      ..locked = true
      ..charging = false;
    links.add(link);
    return link;
  }

  void advertise() => streams.last.add(beacon());
}

Dashboard dashboard(
  StreamRadio radio, {
  bool watch = false,
  List<Duration> delays = const [Duration(milliseconds: 50)],
}) {
  final vault = MemoryVault()
    ..saved = Profile(target, fixtureOwner)
    ..settings = Preferences(
      stayConnectedWhenLocked: watch,
      alerts: false,
    ).encode();
  return Dashboard(
    vault: vault,
    radio: radio,
    notifications: WatchTestNotifications(),
    reconnectDelays: delays,
    backgroundPollInterval: tick,
  );
}

Future<void> start(WidgetTester tester, Dashboard d, StreamRadio radio) async {
  final run = d.start();
  await tester.pump(tick);
  radio.advertise();
  await tester.pump(const Duration(seconds: 2));
  await run;
  expect(d.data?.locked, isTrue);
}

void main() {
  for (final watch in [false, true]) {
    for (final during in [false, true]) {
      testWidgets(
        'Reconnect across pause, watch=$watch, beacon during pause=$during',
        (tester) async {
          final radio = StreamRadio();
          final d = dashboard(radio, watch: watch);
          await start(tester, d, radio);
          expect(d.monitoring, watch);
          final run = d.reconnect();
          await tester.pump(tick);
          d.background();
          if (during) radio.advertise();
          await tester.pump(const Duration(milliseconds: 4900));
          expect(d.busy, isTrue);
          expect(d.error, isNull);
          expect(radio.links, hasLength(1));
          expect(radio.stops, during ? 2 : 1);
          d.resume();
          await d.checkOnResume();
          if (!during) radio.advertise();
          await tester.pump(const Duration(seconds: 2));
          await run;
          expect(radio.scans, [false, false]);
          expect(radio.stops, 2);
          expect(radio.links, hasLength(2));
          expect(radio.writes, 0);
          expect(d.error, isNull);
          expect(d.monitoring, watch);
          d.dispose();
        },
      );
    }
  }

  testWidgets(
    'First read survives repeated quick switches and only connects in foreground',
    (tester) async {
      final radio = StreamRadio();
      final d = dashboard(radio);
      final run = d.start();
      await tester.pump(tick);
      for (var i = 0; i < 3; i++) {
        d.background();
        await tester.pump(const Duration(seconds: 1));
        d.resume();
        await d.checkOnResume();
        await tester.pump(tick);
        expect(radio.scans, [false]);
        expect(radio.stops, 0);
      }
      radio.advertise();
      await tester.pump(const Duration(seconds: 2));
      await run;
      expect(radio.links, hasLength(1));
      expect(d.error, isNull);
      d.dispose();
    },
  );

  testWidgets(
    'Grace expires at five seconds, including resume during BLE teardown',
    (tester) async {
      final radio = StreamRadio()..teardown = Completer<void>();
      final d = dashboard(radio);
      final run = d.start();
      await tester.pump(tick);
      d.background();
      await tester.pump(const Duration(seconds: 5));
      expect(radio.stops, 1);
      d.resume();
      final check = d.checkOnResume();
      await tester.pump(tick);
      expect(radio.scans, [false]);
      radio.teardown!.complete();
      await tester.pump(tick);
      await run;
      expect(d.error, isNull);
      expect(radio.scans, [false, false]);
      radio.advertise();
      await tester.pump(const Duration(seconds: 2));
      await check;
      expect(radio.links, hasLength(1));
      expect(radio.writes, 0);
      d.dispose();
    },
  );

  for (final action in ['motor', 'setup', 'forget', 'disconnect', 'dispose']) {
    testWidgets('$action invalidates a pending scan without connecting', (
      tester,
    ) async {
      final radio = StreamRadio();
      final d = dashboard(radio);
      await start(tester, d, radio);
      await d.release();
      final run = d.run(
        desired: action == 'motor' ? false : null,
        setup: action == 'setup' ? fixtureOwner : null,
      );
      await tester.pump(tick);
      expect(radio.scans, [false, false]);
      switch (action) {
        case 'motor':
        case 'setup':
          d.background();
          d.resume();
        case 'forget':
          await d.forget();
        case 'disconnect':
          await d.disconnectFromNotification();
          d.background();
          d.resume();
          await d.checkOnResume();
        case 'dispose':
          d.dispose();
      }
      radio.advertise();
      await tester.pump(tick);
      await run;
      expect(radio.stops, 2);
      expect(radio.links, hasLength(1));
      expect(radio.writes, 0);
      if (action == 'forget') expect(d.paired, isFalse);
      if (action == 'disconnect') expect(d.error, contains('Disconnected'));
      if (action != 'dispose') d.dispose();
    });
  }

  testWidgets(
    'Resume and manual reconnect cancel only background discovery and await stop',
    (tester) async {
      final radio = StreamRadio();
      final d = dashboard(radio, watch: true);
      await start(tester, d, radio);
      d.background();
      await radio.links.single.close();
      await tester.pump(tick);
      await tester.pump(tick);
      expect(radio.scans, [false, true]);
      radio.teardown = Completer<void>();
      d.resume();
      final check = d.checkOnResume();
      final run = d.reconnect();
      await tester.pump(tick);
      expect(radio.stops, 2);
      expect(radio.scans, [false, true]);
      radio.teardown!.complete();
      await tester.pump(tick);
      expect(radio.scans, [false, true, false]);
      radio.advertise();
      await tester.pump(const Duration(seconds: 2));
      await Future.wait([run, check]);
      expect(radio.links, hasLength(2));
      expect(radio.writes, 0);
      expect(d.error, isNull);
      d.dispose();
    },
  );

  testWidgets('Cancel while preparing never starts a late scan', (
    tester,
  ) async {
    final radio = StreamRadio()..preparation = Completer<void>();
    final d = dashboard(radio);
    final run = d.start();
    await tester.pump(tick);
    d.background();
    await tester.pump(const Duration(seconds: 5));
    await run;
    radio.preparation!.complete();
    await tester.pump(tick);
    expect(radio.scans, isEmpty);
    expect(d.error, isNull);
    d.dispose();
  });

  testWidgets(
    'Budget reserves manual capacity, cancels pending starts and counts actual starts only',
    (tester) async {
      final initial = tester.binding.clock.now();
      final budget = ScanBudget(
        () => tester.binding.clock.now().difference(initial),
      );
      final radio = StreamRadio(budget: budget);
      Future<DiscoveredScooter> scan(ScanToken token, bool background) =>
          radio.findScooter(
            ScanRequest(
              token: token,
              expectedId: target,
              background: background,
            ),
          );
      for (var i = 0; i < 4; i++) {
        final run = scan(ScanToken(), true);
        await tester.pump();
        radio.advertise();
        await tester.pump();
        await run;
      }
      final token = ScanToken();
      final bg = expectLater(scan(token, true), throwsA(isA<ScanCancelled>()));
      await tester.pump();
      expect(radio.scans, hasLength(4));
      token.cancel();
      await tester.pump();
      await bg;
      final manual = scan(ScanToken(), false);
      await tester.pump();
      radio.advertise();
      await tester.pump();
      await manual;
      final next = scan(ScanToken(), false);
      await tester.pump();
      await tester.pump(const Duration(seconds: 30));
      expect(radio.scans, hasLength(5));
      await tester.pump(const Duration(seconds: 1));
      expect(radio.scans, [true, true, true, true, false, false]);
      radio.advertise();
      await tester.pump();
      await next;
    },
  );

  testWidgets(
    'Only failed background attempts increase backoff, manual success resets it',
    (tester) async {
      final radio = StreamRadio();
      final d = dashboard(
        radio,
        watch: true,
        delays: const [tick, Duration(seconds: 2)],
      );
      await start(tester, d, radio);
      d.background();
      await radio.links.single.close();
      await tester.pump(tick);
      // Return before the first backoff timer fires, then immediately leave.
      d.resume();
      d.background();
      await tester.pump(tick);
      expect(radio.scans, [false, true]);
      radio.streams.last.addError(StateError('test'));
      await tester.pump();
      await tester.pump(tick);
      expect(radio.scans, [false, true]);
      await tester.pump(const Duration(seconds: 2));
      expect(radio.scans, [false, true, true]);
      d.resume();
      final manual = d.reconnect();
      await tester.pump(tick);
      radio.advertise();
      await tester.pump(const Duration(seconds: 2));
      await manual;
      d.background();
      await radio.links.last.close();
      await tester.pump(tick);
      await tester.pump(tick);
      expect(radio.scans, [false, true, true, false, true]);
      await d.disconnectFromNotification();
      await tester.pump(tick);
      expect(radio.stops, 5);
      expect(radio.writes, 0);
      d.dispose();
    },
  );

  testWidgets(
    'A paused manual read expires before watch resumes with a filtered search',
    (tester) async {
      final radio = StreamRadio();
      final d = dashboard(radio, watch: true);
      await start(tester, d, radio);
      final manual = d.reconnect();
      await tester.pump(tick);
      d.background();
      await tester.pump(const Duration(seconds: 5));
      await manual;
      expect(radio.stops, 2);
      expect(d.error, isNull);
      expect(d.watchPhase, WatchPhase.outOfRange);
      await tester.pump(tick);
      expect(radio.scans, [false, false, true]);
      radio.streams.last.add(beacon(id: 'another scooter'));
      radio.streams.last.add(beacon(compatible: false));
      await tester.pump(tick);
      expect(radio.links, hasLength(1));
      radio.advertise();
      await tester.pump(const Duration(seconds: 2));
      expect(d.watchPhase, WatchPhase.connected);
      expect(radio.links, hasLength(2));
      expect(radio.writes, 0);
      d.dispose();
    },
  );

  testWidgets(
    'Motor commands cannot be queued while Android scan capacity is exhausted',
    (tester) async {
      final initial = tester.binding.clock.now();
      final budget = ScanBudget(
        () => tester.binding.clock.now().difference(initial),
      );
      final radio = StreamRadio(budget: budget);
      final d = dashboard(radio);
      await start(tester, d, radio);
      await d.release();
      for (var i = 0; i < 4; i++) {
        expect(budget.reserve(background: false), Duration.zero);
      }
      await d.run(desired: false);
      expect(d.error, contains('Bluetooth is busy'));
      expect(d.busy, isFalse);
      await tester.pump(const Duration(seconds: 35));
      expect(radio.scans, [false]);
      expect(radio.writes, 0);
      d.dispose();
    },
  );

  testWidgets('A delayed search cannot start while the dashboard is hidden', (
    tester,
  ) async {
    final initial = tester.binding.clock.now();
    final budget = ScanBudget(
      () => tester.binding.clock.now().difference(initial),
    );
    for (var i = 0; i < 5; i++) {
      budget.reserve(background: false);
    }
    final radio = StreamRadio(budget: budget);
    final d = dashboard(radio);
    final run = d.start();
    await tester.pump(tick);
    expect(d.progress, 'Waiting for Bluetooth…');
    await tester.pump(const Duration(seconds: 29));
    d.background();
    await tester.pump(const Duration(seconds: 3));
    expect(radio.scans, isEmpty);
    d.resume();
    await tester.pump();
    expect(radio.scans, [false]);
    radio.advertise();
    await tester.pump(const Duration(seconds: 2));
    await run;
    expect(d.error, isNull);
    d.dispose();
  });

  for (final kind in [
    'no signals',
    'other devices',
    'wrong target',
    'error',
    'stopped',
  ]) {
    testWidgets('Discovery distinguishes $kind without connecting', (
      tester,
    ) async {
      final radio = StreamRadio();
      final d = dashboard(radio);
      final run = d.start();
      await tester.pump(tick);
      final stream = radio.streams.single;
      switch (kind) {
        case 'other devices':
          stream.add(beacon(compatible: false));
        case 'wrong target':
          stream.add(beacon(id: 'other'));
        case 'stopped':
          await stream.close();
        case 'error':
          stream.addError(StateError('test'));
      }
      await tester.pump(const Duration(seconds: 12));
      await run;
      expect(radio.links, isEmpty);
      expect(radio.stops, 1);
      expect(
        d.error,
        contains(switch (kind) {
          'no signals' => 'No Bluetooth signals',
          'wrong target' => 'Only other scooters',
          'stopped' => 'Bluetooth scan stopped',
          'error' => 'Scan failed',
          _ => 'Scooter not found',
        }),
      );
      d.dispose();
    });
  }
}
