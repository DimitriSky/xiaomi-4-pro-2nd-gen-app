import 'dart:async';

import 'package:flutter/material.dart' hide Radio;
import 'package:flutter_test/flutter_test.dart';
import 'package:scooter_key/appearance.dart';
import 'package:scooter_key/bluetooth.dart';
import 'package:scooter_key/charging.dart';
import 'package:scooter_key/glass.dart';
import 'package:scooter_key/main.dart';
import 'package:scooter_key/protocol.dart';
import 'package:scooter_key/scooter.dart';

import 'session_test.dart' show MemoryVault, Peripheral, fixtureOwner;
import 'theme_helpers.dart' show prepareTheme;

class WatchTestNotifications extends ChargeNotifications {
  bool running = false;
  int starts = 0;
  int stops = 0;
  final notices = <WatchNotice>[];
  final alerts = <int>[];
  void Function()? _handler;

  @override
  void attachDisconnectHandler(void Function()? handler) {
    _handler = handler;
  }

  void tapDisconnect() => _handler?.call();

  @override
  Future<bool> start() => startWatch(null);

  @override
  Future<bool> startWatch(WatchNotice? notice) async {
    starts++;
    running = true;
    if (notice != null) notices.add(notice);
    return true;
  }

  @override
  Future<void> updateWatch(WatchNotice notice) async {
    notices.add(notice);
  }

  @override
  Future<void> stop() async {
    stops++;
    running = false;
  }

  @override
  Future<void> alert(int level) async {
    alerts.add(level);
  }
}

class ScriptedRadio extends Radio {
  ScriptedRadio({required this.peripherals});

  final List<Peripheral> peripherals;
  int fgScans = 0;
  int bgScans = 0;
  int connects = 0;
  int failNextFgScans = 0;
  int failNextBgScans = 0;
  int cancelCalls = 0;
  Completer<void>? holdBgScan;
  Completer<void>? holdConnect;
  Completer<void>? connectStarted;
  Completer<void>? _bgCancel;

  @override
  void cancelScan() {
    cancelCalls++;
    final c = _bgCancel;
    if (c != null && !c.isCompleted) c.complete();
  }

  @override
  Future<String> find(
    String? expected,
    Future<String?> Function(List<String>) select,
  ) async {
    fgScans++;
    if (failNextFgScans > 0) {
      failNextFgScans--;
      throw const Trouble('Scooter not found.');
    }
    return 'local-test-1234';
  }

  @override
  Future<String> findInBackground(String? expected) async {
    bgScans++;
    if (holdBgScan != null) {
      _bgCancel = Completer<void>();
      await Future.any([holdBgScan!.future, _bgCancel!.future]);
      if (_bgCancel!.isCompleted) {
        throw const Trouble('Scan cancelled.');
      }
    }
    if (failNextBgScans > 0) {
      failNextBgScans--;
      throw const Trouble('Scooter not found.');
    }
    return 'local-test-1234';
  }

  @override
  Future<Link> connect(String id) async {
    final idx = connects < peripherals.length
        ? connects
        : peripherals.length - 1;
    connects++;
    if (connectStarted != null && !connectStarted!.isCompleted) {
      connectStarted!.complete();
    }
    if (holdConnect != null) {
      await holdConnect!.future;
    }
    return peripherals[idx];
  }
}

MemoryVault _vault({
  bool stayConnected = true,
  int minutes = 30,
  bool alerts = true,
}) => MemoryVault()
  ..saved = Profile('local-test-1234', fixtureOwner)
  ..settings = Preferences(
    finish: Finish.night2,
    alerts: alerts,
    stayConnectedWhenLocked: stayConnected,
    lockKeepAliveMinutes: minutes,
  ).encode();

Future<void> _start(WidgetTester tester, Dashboard d) async {
  final start = d.start();
  await tester.pump(const Duration(seconds: 5));
  await start;
}

Future<void> _drain(WidgetTester tester, {int ticks = 8}) async {
  for (var i = 0; i < ticks; i++) {
    await tester.pump(const Duration(milliseconds: 250));
  }
}

void main() {
  setUpAll(loadGlass);

  test(
    'Preferences keep-alive defaults, persistence and clamping up to 3h',
    () {
      const def = Preferences();
      expect(def.stayConnectedWhenLocked, isFalse);
      expect(def.lockKeepAliveMinutes, 30);

      final encoded = const Preferences(
        stayConnectedWhenLocked: true,
        lockKeepAliveMinutes: 180,
      ).encode();
      final restored = Preferences.decode(encoded);
      expect(restored.stayConnectedWhenLocked, isTrue);
      expect(restored.lockKeepAliveMinutes, 180);

      expect(
        Preferences.decode('{"lockKeepAliveMinutes":999}').lockKeepAliveMinutes,
        180,
      );
      expect(
        Preferences.decode('{"lockKeepAliveMinutes":1}').lockKeepAliveMinutes,
        5,
      );
      expect(
        Preferences.decode('{"lockKeepAliveMinutes":"bad"}')
            .lockKeepAliveMinutes,
        30,
      );
      expect(Preferences.formatKeepAlive(30), '30m');
      expect(Preferences.formatKeepAlive(60), '1h');
      expect(Preferences.formatKeepAlive(125), '2h 5m');
      expect(Preferences.formatKeepAlive(180), '3h');
    },
  );

  testWidgets(
    'locked scooter survives artificial background drop, shows out-of-range notice, and auto-reconnects read-only',
    (tester) async {
      final p1 = Peripheral()
        ..locked = true
        ..charging = false
        ..battery = 84;
      final p2 = Peripheral()
        ..locked = true
        ..charging = false
        ..battery = 83;
      final radio = ScriptedRadio(peripherals: [p1, p2])..failNextBgScans = 1;
      final n = WatchTestNotifications();
      final now = DateTime(2026, 12, 23, 21, 40);
      final d = Dashboard(
        radio: radio,
        notifications: n,
        vault: _vault(stayConnected: true, minutes: 30, alerts: false),
        clock: () => now,
        reconnectDelays: const [
          Duration(milliseconds: 100),
          Duration(milliseconds: 100),
        ],
        backgroundPollInterval: const Duration(milliseconds: 200),
      )..select = (_) async => null;

      await _start(tester, d);
      expect(d.data?.locked, isTrue);
      expect(d.monitoring, isTrue);
      expect(d.watchPhase, WatchPhase.connected);
      expect(n.running, isTrue);
      expect(n.notices.first.title, 'Scooter locked · Ready');
      expect(n.notices.first.text, contains('30m left'));
      expect(
        n.notices.any(
          (x) => x.title == 'Scooter locked · Ready' && x.text.contains('84%'),
        ),
        isTrue,
      );

      // Minimize app and artificially drop the active BLE link.
      d.background();
      await p1.close();
      await _drain(tester, ticks: 14);

      expect(d.monitoring, isTrue);
      expect(n.running, isTrue);
      expect(radio.bgScans, greaterThanOrEqualTo(2));
      expect(radio.connects, 2);
      expect(d.watchPhase, WatchPhase.connected);
      expect(d.data?.battery, 83);
      expect(p1.writes + p2.writes, 0);
      expect(n.notices.any((x) => x.title.contains('Out of range')), isTrue);
      expect(n.notices.any((x) => x.title.contains('Reconnecting')), isTrue);
      expect(n.notices.last.title, 'Scooter locked · Ready');
      expect(n.notices.last.text, contains('83%'));

      await d.release();
      expect(n.running, isFalse);
      expect(p2.closed, isTrue);
    },
  );

  testWidgets(
    'locked scooter with toggle OFF does not keep alive or reconnect after backgrounding',
    (tester) async {
      final p1 = Peripheral()
        ..locked = true
        ..charging = false
        ..battery = 84;
      final radio = ScriptedRadio(peripherals: [p1]);
      final n = WatchTestNotifications();
      final d = Dashboard(
        radio: radio,
        notifications: n,
        vault: _vault(stayConnected: false, alerts: false),
        reconnectDelays: const [Duration(milliseconds: 50)],
        backgroundPollInterval: const Duration(milliseconds: 100),
      )..select = (_) async => null;

      await _start(tester, d);
      expect(d.monitoring, isFalse);
      expect(n.running, isFalse);

      d.background();
      await tester.pump(const Duration(seconds: 6));
      expect(p1.closed, isTrue);
      expect(radio.bgScans, 0);
      expect(n.starts, 0);
    },
  );

  testWidgets(
    'charging below 90% auto-reconnects after artificial drop, fires 90% alert, and stops cleanly',
    (tester) async {
      final p1 = Peripheral()
        ..locked = false
        ..charging = true
        ..battery = 74;
      final p2 = Peripheral()
        ..locked = false
        ..charging = true
        ..battery = 88;
      final radio = ScriptedRadio(peripherals: [p1, p2]);
      final n = WatchTestNotifications();
      final d = Dashboard(
        radio: radio,
        notifications: n,
        vault: _vault(stayConnected: false, alerts: true),
        reconnectDelays: const [Duration(milliseconds: 80)],
        backgroundPollInterval: const Duration(milliseconds: 200),
      )..select = (_) async => null;

      await _start(tester, d);
      expect(d.monitoring, isTrue);
      expect(n.running, isTrue);
      expect(n.notices.first.title, contains('Charging 74%'));

      // Walk away -> artificial disconnect during charging below 90%.
      d.background();
      await p1.close();
      await _drain(tester, ticks: 10);

      expect(radio.bgScans, greaterThanOrEqualTo(1));
      expect(radio.connects, 2);
      expect(d.monitoring, isTrue);
      expect(d.data?.battery, 88);
      expect(n.alerts, isEmpty);

      // Battery reaches 90% -> alert fires, service stops, no more reconnects.
      p2.battery = 90;
      await _drain(tester, ticks: 10);

      expect(n.alerts, [90]);
      expect(d.monitoring, isFalse);
      expect(n.running, isFalse);
      expect(p2.closed, isTrue);
      expect(radio.bgScans, 1);
      expect(p1.writes + p2.writes, 0);
    },
  );

  testWidgets(
    'charging drop where scooter returns already at 92% (unlocked) alerts once and stops without further reconnects',
    (tester) async {
      final p1 = Peripheral()
        ..locked = false
        ..charging = true
        ..battery = 80;
      final p2 = Peripheral()
        ..locked = false
        ..charging = true
        ..battery = 92;
      final radio = ScriptedRadio(peripherals: [p1, p2]);
      final n = WatchTestNotifications();
      final d = Dashboard(
        radio: radio,
        notifications: n,
        vault: _vault(stayConnected: false, alerts: true),
        reconnectDelays: const [Duration(milliseconds: 80)],
        backgroundPollInterval: const Duration(milliseconds: 200),
      )..select = (_) async => null;

      await _start(tester, d);
      d.background();
      await p1.close();
      await _drain(tester, ticks: 10);

      expect(n.alerts, [92]);
      expect(d.monitoring, isFalse);
      expect(n.running, isFalse);
      expect(p2.closed, isTrue);
      final scansAfter = radio.bgScans;
      await _drain(tester, ticks: 8);
      expect(radio.bgScans, scansAfter);
    },
  );

  testWidgets(
    'charging drop where charger was unplugged (unlocked) stops cleanly after checking once',
    (tester) async {
      final p1 = Peripheral()
        ..locked = false
        ..charging = true
        ..battery = 75;
      final p2 = Peripheral()
        ..locked = false
        ..charging = false
        ..battery = 76;
      final radio = ScriptedRadio(peripherals: [p1, p2]);
      final n = WatchTestNotifications();
      final d = Dashboard(
        radio: radio,
        notifications: n,
        vault: _vault(stayConnected: true, alerts: true),
        reconnectDelays: const [Duration(milliseconds: 80)],
        backgroundPollInterval: const Duration(milliseconds: 200),
      )..select = (_) async => null;

      await _start(tester, d);
      d.background();
      await p1.close();
      await _drain(tester, ticks: 10);

      expect(n.alerts, isEmpty);
      expect(d.monitoring, isFalse);
      expect(n.running, isFalse);
      expect(p2.closed, isTrue);
      final scansAfter = radio.bgScans;
      await _drain(tester, ticks: 8);
      expect(radio.bgScans, scansAfter);
    },
  );

  testWidgets(
    'both locked and charging below 90%: reaching 90% fires alert and stays alive for lock watch',
    (tester) async {
      final p1 = Peripheral()
        ..locked = true
        ..charging = true
        ..battery = 85;
      final radio = ScriptedRadio(peripherals: [p1]);
      final n = WatchTestNotifications();
      final d = Dashboard(
        radio: radio,
        notifications: n,
        vault: _vault(stayConnected: true, minutes: 45, alerts: true),
        reconnectDelays: const [Duration(milliseconds: 80)],
        backgroundPollInterval: const Duration(milliseconds: 200),
      )..select = (_) async => null;

      await _start(tester, d);
      expect(d.monitoring, isTrue);
      d.background();
      p1.battery = 90;
      await _drain(tester, ticks: 10);

      expect(n.alerts, [90]);
      expect(d.monitoring, isTrue);
      expect(n.running, isTrue);
      expect(p1.closed, isFalse);
      expect(n.notices.last.title, 'Scooter locked · Ready');

      await d.release();
    },
  );

  testWidgets(
    'unlocked and not charging (or >= 90%) never starts watch or reconnects',
    (tester) async {
      for (final (charging, battery) in [(false, 50), (true, 95)]) {
        final p1 = Peripheral()
          ..locked = false
          ..charging = charging
          ..battery = battery;
        final radio = ScriptedRadio(peripherals: [p1]);
        final n = WatchTestNotifications();
        final d = Dashboard(
          radio: radio,
          notifications: n,
          vault: _vault(stayConnected: true, alerts: true),
          reconnectDelays: const [Duration(milliseconds: 50)],
          backgroundPollInterval: const Duration(milliseconds: 100),
        )..select = (_) async => null;

        await _start(tester, d);
        expect(d.monitoring, isFalse);
        expect(n.running, isFalse);

        d.background();
        await tester.pump(const Duration(seconds: 6));
        expect(p1.closed, isTrue);
        expect(radio.bgScans, 0);
      }
    },
  );

  testWidgets(
    'Disconnect button on notification closes BLE immediately and prevents auto-reconnect',
    (tester) async {
      final p1 = Peripheral()
        ..locked = true
        ..charging = false
        ..battery = 84;
      final radio = ScriptedRadio(peripherals: [p1]);
      final n = WatchTestNotifications();
      final d = Dashboard(
        radio: radio,
        notifications: n,
        vault: _vault(stayConnected: true, minutes: 30, alerts: false),
        reconnectDelays: const [Duration(milliseconds: 60)],
        backgroundPollInterval: const Duration(milliseconds: 120),
      )..select = (_) async => null;

      await _start(tester, d);
      expect(d.monitoring, isTrue);
      expect(n.running, isTrue);

      d.background();
      n.tapDisconnect();
      await _drain(tester, ticks: 8);

      expect(d.monitoring, isFalse);
      expect(n.running, isFalse);
      expect(p1.closed, isTrue);
      expect(radio.bgScans, 0);
      expect(d.error, contains('Disconnected'));
    },
  );

  testWidgets('parking time limit expires and stops background watch cleanly', (
    tester,
  ) async {
    final p1 = Peripheral()
      ..locked = true
      ..charging = false
      ..battery = 84;
    final radio = ScriptedRadio(peripherals: [p1]);
    final n = WatchTestNotifications();
    var currentTime = DateTime(2026, 12, 23, 12, 0);
    final d = Dashboard(
      radio: radio,
      notifications: n,
      vault: _vault(stayConnected: true, minutes: 5, alerts: false),
      clock: () => currentTime,
      reconnectDelays: const [Duration(seconds: 10)],
      backgroundPollInterval: const Duration(seconds: 30),
    )..select = (_) async => null;

    await _start(tester, d);
    expect(d.monitoring, isTrue);
    d.background();
    currentTime = currentTime.add(const Duration(minutes: 6));
    await tester.pump(const Duration(minutes: 5, seconds: 1));
    await _drain(tester, ticks: 4);

    expect(d.monitoring, isFalse);
    expect(n.running, isFalse);
    expect(p1.closed, isTrue);
  });

  testWidgets(
    'resuming while background scan is active cancels background scan without duplicate connections',
    (tester) async {
      final p1 = Peripheral()
        ..locked = true
        ..charging = false
        ..battery = 84;
      final p2 = Peripheral()
        ..locked = true
        ..charging = false
        ..battery = 82;
      final hold = Completer<void>();
      final radio = ScriptedRadio(peripherals: [p1, p2])..holdBgScan = hold;
      final n = WatchTestNotifications();
      final d = Dashboard(
        radio: radio,
        notifications: n,
        vault: _vault(stayConnected: true, minutes: 30, alerts: false),
        reconnectDelays: const [Duration(milliseconds: 60)],
        backgroundPollInterval: const Duration(milliseconds: 120),
      )..select = (_) async => null;

      await _start(tester, d);
      d.background();
      await p1.close();
      await tester.pump(const Duration(milliseconds: 350));
      expect(radio.bgScans, 1);

      // User returns while background scan is still running.
      radio.holdBgScan = null;
      d.resume();
      final check = d.checkOnResume();
      await _drain(tester, ticks: 10);
      await check;

      expect(radio.cancelCalls, greaterThanOrEqualTo(1));
      expect(radio.fgScans, 2);
      expect(radio.connects, 2);
      expect(d.watchPhase, WatchPhase.connected);
      expect(d.data?.battery, 82);
      await d.release();
    },
  );

  testWidgets(
    'Settings shows Stay connected when locked in its own block with 30m default and max 3h limit',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(390, 820);
      addTearDown(tester.view.reset);
      final vault = MemoryVault()..settings = '{}';
      final d = Dashboard(vault: vault);
      await prepareTheme(tester, d);
      await tester.pumpWidget(ScooterApp(d));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Settings'));
      await tester.pumpAndSettle();

      final toggle = find.text('Stay connected when locked');
      await tester.scrollUntilVisible(
        toggle,
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.ensureVisible(toggle);
      await tester.pumpAndSettle();
      expect(find.text('Background connection'), findsOneWidget);
      expect(find.text('Time limit'), findsNothing);

      await tester.tap(toggle);
      await tester.pumpAndSettle();
      expect(d.preferences.stayConnectedWhenLocked, isTrue);
      expect(d.preferences.lockKeepAliveMinutes, 30);
      expect(find.text('Time limit'), findsOneWidget);
      expect(find.text('3h'), findsOneWidget);

      await tester.ensureVisible(find.text('3h'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('3h'));
      await tester.pumpAndSettle();
      expect(d.preferences.lockKeepAliveMinutes, 180);

      final saved = await vault.preferences();
      expect(saved.stayConnectedWhenLocked, isTrue);
      expect(saved.lockKeepAliveMinutes, 180);
    },
  );

  testWidgets(
    'resuming while out of range preserves watch, parkUntil and cached data, then auto-reconnects when backgrounded (P1-1)',
    (tester) async {
      final p1 = Peripheral()
        ..locked = true
        ..charging = false
        ..battery = 84;
      final p2 = Peripheral()
        ..locked = true
        ..charging = false
        ..battery = 83;
      final radio = ScriptedRadio(peripherals: [p1, p2]);
      final n = WatchTestNotifications();
      final now = DateTime(2026, 12, 23, 14, 0);
      final d = Dashboard(
        radio: radio,
        notifications: n,
        vault: _vault(stayConnected: true, minutes: 30, alerts: false),
        clock: () => now,
        reconnectDelays: const [Duration(seconds: 5)],
        backgroundPollInterval: const Duration(milliseconds: 200),
      )..select = (_) async => null;

      await _start(tester, d);
      expect(d.monitoring, isTrue);
      final savedParkUntil = d.parkUntil;
      expect(savedParkUntil, isNotNull);

      // Walk into store: BLE drops in background.
      d.background();
      await p1.close();
      await _drain(tester, ticks: 2);
      expect(d.monitoring, isTrue);
      expect(d.watchPhase, WatchPhase.outOfRange);

      // Unlock phone inside store: foreground scan fails.
      radio.failNextFgScans = 1;
      d.resume();
      final check = d.checkOnResume();
      await _drain(tester, ticks: 4);
      await check;

      expect(d.monitoring, isTrue);
      expect(n.running, isTrue);
      expect(d.parkUntil, savedParkUntil);
      expect(d.data?.battery, 84);
      expect(d.watchPhase, WatchPhase.outOfRange);

      // Put phone back in pocket and walk out of store: auto-reconnect works!
      d.background();
      await tester.pump(const Duration(seconds: 6));
      await _drain(tester, ticks: 6);

      expect(radio.bgScans, greaterThanOrEqualTo(1));
      expect(radio.connects, 2);
      expect(d.watchPhase, WatchPhase.connected);
      expect(d.data?.battery, 83);

      await d.release();
    },
  );

  testWidgets(
    'BLE drop while foregrounded followed by background() still auto-reconnects (P1-2)',
    (tester) async {
      final p1 = Peripheral()
        ..locked = true
        ..charging = false
        ..battery = 80;
      final p2 = Peripheral()
        ..locked = true
        ..charging = false
        ..battery = 79;
      final radio = ScriptedRadio(peripherals: [p1, p2]);
      final n = WatchTestNotifications();
      final d = Dashboard(
        radio: radio,
        notifications: n,
        vault: _vault(stayConnected: true, minutes: 30, alerts: false),
        reconnectDelays: const [Duration(milliseconds: 80)],
        backgroundPollInterval: const Duration(milliseconds: 200),
      )..select = (_) async => null;

      await _start(tester, d);
      expect(d.monitoring, isTrue);

      // Drop BLE while app is still in foreground.
      await p1.close();
      await tester.pump(const Duration(seconds: 4));
      await _drain(tester, ticks: 4);
      expect(d.monitoring, isTrue);
      expect(d.watchPhase, WatchPhase.outOfRange);
      expect(d.error, contains('Connection lost'));
      expect(radio.bgScans, 0);

      // Now minimize app -> should immediately schedule background reconnect.
      d.background();
      await _drain(tester, ticks: 10);

      expect(radio.bgScans, greaterThanOrEqualTo(1));
      expect(radio.connects, 2);
      expect(d.watchPhase, WatchPhase.connected);
      expect(d.data?.battery, 79);

      await d.release();
    },
  );

  testWidgets(
    'user run(desired: false) while background reconnect is mid-connect serializes via busy without duplicate connects (P1-3)',
    (tester) async {
      final p1 = Peripheral()
        ..locked = true
        ..charging = false
        ..battery = 84;
      final p2 = Peripheral()
        ..locked = true
        ..charging = false
        ..battery = 84;
      final p3 = Peripheral()
        ..locked = true
        ..charging = false
        ..battery = 84;
      final connectStarted = Completer<void>();
      final holdConnect = Completer<void>();
      final radio = ScriptedRadio(peripherals: [p1, p2, p3]);
      final n = WatchTestNotifications();
      final d = Dashboard(
        radio: radio,
        notifications: n,
        vault: _vault(stayConnected: true, minutes: 30, alerts: false),
        reconnectDelays: const [Duration(milliseconds: 60)],
        backgroundPollInterval: const Duration(milliseconds: 120),
      )..select = (_) async => null;

      await _start(tester, d);
      expect(radio.connects, 1);

      // Drop in background and hold the reconnect inside radio.connect().
      radio
        ..connectStarted = connectStarted
        ..holdConnect = holdConnect;
      d.background();
      await p1.close();
      await tester.pump(const Duration(milliseconds: 250));
      await connectStarted.future;
      expect(radio.connects, 2);

      // User resumes and immediately triggers Unlock + a second concurrent Unlock.
      d.resume();
      final check = d.checkOnResume();
      final unlock1 = d.run(desired: false);
      expect(d.busy, isTrue);
      final unlock2 = d.run(desired: false);
      await tester.pump(const Duration(milliseconds: 50));

      // Release held connect; unlock1 finishes using its own serialized turn, unlock2 was rejected.
      holdConnect.complete();
      radio.holdConnect = null;
      await _drain(tester, ticks: 12);
      await Future.wait([check, unlock1, unlock2]);

      expect(d.data?.locked, isFalse);
      expect(p2.writes + p3.writes, 1);
      expect(radio.connects, 3);
      await d.release();
    },
  );

  testWidgets(
    'parking expiry while foregrounded does not resurrect parkUntil on later polls (P2-2)',
    (tester) async {
      final p1 = Peripheral()
        ..locked = true
        ..charging = false
        ..battery = 84;
      final radio = ScriptedRadio(peripherals: [p1]);
      final n = WatchTestNotifications();
      var currentTime = DateTime(2026, 12, 23, 12, 0);
      final d = Dashboard(
        radio: radio,
        notifications: n,
        vault: _vault(stayConnected: true, minutes: 5, alerts: false),
        clock: () => currentTime,
        reconnectDelays: const [Duration(seconds: 10)],
        backgroundPollInterval: const Duration(seconds: 30),
      )..select = (_) async => null;

      await _start(tester, d);
      expect(d.monitoring, isTrue);
      expect(d.parkUntil, isNotNull);

      // Expire while still in foreground.
      currentTime = currentTime.add(const Duration(minutes: 6));
      await tester.pump(const Duration(minutes: 5, seconds: 1));
      await _drain(tester, ticks: 4);

      expect(d.monitoring, isFalse);
      expect(d.parkUntil, isNull);
      expect(d.lockWatchMinutesLeft, isNull);

      // Let several foreground telemetry polls run (12s+ each).
      await tester.pump(const Duration(seconds: 30));
      await _drain(tester, ticks: 4);

      expect(d.monitoring, isFalse);
      expect(d.parkUntil, isNull);
      expect(n.running, isFalse);
      await d.release();
    },
  );

  testWidgets(
    'charging below 90% out-of-range stops cleanly once maxOutOfRangeDuration elapses (P2-1)',
    (tester) async {
      final p1 = Peripheral()
        ..locked = false
        ..charging = true
        ..battery = 75;
      final radio = ScriptedRadio(peripherals: [p1])..failNextBgScans = 100;
      final n = WatchTestNotifications();
      var currentTime = DateTime(2026, 12, 23, 18, 0);
      final d = Dashboard(
        radio: radio,
        notifications: n,
        vault: _vault(stayConnected: false, alerts: true),
        clock: () => currentTime,
        reconnectDelays: const [Duration(seconds: 10)],
        backgroundPollInterval: const Duration(milliseconds: 200),
        maxOutOfRangeDuration: const Duration(minutes: 2),
      )..select = (_) async => null;

      await _start(tester, d);
      expect(d.monitoring, isTrue);

      d.background();
      await p1.close();
      await _drain(tester, ticks: 4);
      expect(d.monitoring, isTrue);
      expect(d.watchPhase, WatchPhase.outOfRange);

      // Advance clock past maxOutOfRangeDuration.
      currentTime = currentTime.add(const Duration(minutes: 3));
      await tester.pump(const Duration(seconds: 15));
      await _drain(tester, ticks: 4);

      expect(d.monitoring, isFalse);
      expect(n.running, isFalse);
      expect(d.error, contains('Out of range limit'));
    },
  );

  testWidgets(
    'notification stays Out of range without flickering to Reconnecting while background scan fails (P3-1)',
    (tester) async {
      final p1 = Peripheral()
        ..locked = true
        ..charging = false
        ..battery = 84;
      final radio = ScriptedRadio(peripherals: [p1])..failNextBgScans = 100;
      final n = WatchTestNotifications();
      final d = Dashboard(
        radio: radio,
        notifications: n,
        vault: _vault(stayConnected: true, minutes: 30, alerts: false),
        reconnectDelays: const [
          Duration(milliseconds: 80),
          Duration(milliseconds: 80),
          Duration(milliseconds: 80),
        ],
        backgroundPollInterval: const Duration(milliseconds: 200),
      )..select = (_) async => null;

      await _start(tester, d);
      d.background();
      await p1.close();
      await _drain(tester, ticks: 8);

      expect(radio.bgScans, greaterThanOrEqualTo(2));
      expect(n.notices.any((x) => x.title.contains('Out of range')), isTrue);
      expect(n.notices.any((x) => x.title.contains('Reconnecting')), isFalse);
      await d.release();
    },
  );
}
