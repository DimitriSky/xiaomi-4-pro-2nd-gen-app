import 'dart:async';

import 'package:flutter/material.dart' hide Radio;
import 'package:flutter/services.dart';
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
  bool allowStart = true;
  int starts = 0;
  int stops = 0;
  final notices = <WatchNotice>[];
  final alerts = <int>[];
  final surviveRecentsCalls = <bool>[];
  final promptPermissionCalls = <bool>[];
  Duration startDelay = Duration.zero;
  void Function()? _handler;

  @override
  Future<void> setSurviveRecents(bool enabled) async {
    surviveRecentsCalls.add(enabled);
  }

  @override
  void attachDisconnectHandler(void Function()? handler) {
    _handler = handler;
  }

  void tapDisconnect() => _handler?.call();

  @override
  Future<bool> start() => startWatch(null);

  @override
  Future<bool> startWatch(
    WatchNotice? notice, {
    bool promptPermission = true,
  }) async {
    starts++;
    promptPermissionCalls.add(promptPermission);
    if (startDelay > Duration.zero) {
      await Future<void>.delayed(startDelay);
    }
    if (!allowStart) return false;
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

class ControlledPeripheral extends Peripheral {
  Duration preWriteReadDelay = Duration.zero;
  void Function(int readTransfers)? onPreWriteRead;
  void Function()? onPostWriteRead;

  @override
  Future<List<int>> receive(int ch, Duration timeout) async {
    if (ch == Session.rx &&
        queues[ch]?.isNotEmpty == true &&
        queues[ch]!.first.first == 1) {
      if (writes == 0) {
        onPreWriteRead?.call(readTransfers);
        if (preWriteReadDelay > Duration.zero) {
          await Future<void>.delayed(preWriteReadDelay);
        }
      } else {
        onPostWriteRead?.call();
      }
    }
    return super.receive(ch, timeout);
  }
}

List<String> _spyMotorSounds() {
  final sounds = <String>[];
  const channel = MethodChannel('scooter/feedback');
  TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      .setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'sound') {
          final args = call.arguments as Map<Object?, Object?>;
          sounds.add(args['kind'] as String);
        }
        return null;
      });
  addTearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
  });
  return sounds;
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

  @override
  Future<DiscoveredScooter> findScooter(ScanRequest request) async {
    if (!request.background) {
      fgScans++;
      if (failNextFgScans > 0) {
        failNextFgScans--;
        throw const Trouble('Scooter not found.');
      }
      return const DiscoveredScooter(id: 'local-test-1234');
    }
    bgScans++;
    if (holdBgScan != null) {
      try {
        await request.token.untilCancelled(holdBgScan!.future);
      } on ScanCancelled {
        cancelCalls++;
        rethrow;
      }
    }
    if (failNextBgScans > 0) {
      failNextBgScans--;
      throw const Trouble('Scooter not found.');
    }
    return const DiscoveredScooter(id: 'local-test-1234');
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
  bool autoConnect = false,
  int autoConnectMinutes = 60,
  bool surviveRecents = false,
}) => MemoryVault()
  ..saved = Profile('local-test-1234', fixtureOwner)
  ..settings = Preferences(
    finish: Finish.night2,
    alerts: alerts,
    stayConnectedWhenLocked: stayConnected,
    lockKeepAliveMinutes: minutes,
    autoConnectInBackground: autoConnect,
    autoConnectMinutes: autoConnectMinutes,
    surviveRecents: surviveRecents,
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

  test('Preferences auto-connect and surviveRecents defaults, persistence and clamping up to 3h', () {
    const def = Preferences();
    expect(def.autoConnectInBackground, isFalse);
    expect(def.autoConnectMinutes, 60);
    expect(def.surviveRecents, isFalse);

    final encoded = const Preferences(
      autoConnectInBackground: true,
      autoConnectMinutes: 180,
      surviveRecents: true,
    ).encode();
    final restored = Preferences.decode(encoded);
    expect(restored.autoConnectInBackground, isTrue);
    expect(restored.autoConnectMinutes, 180);
    expect(restored.surviveRecents, isTrue);

    expect(
      Preferences.decode('{"autoConnectMinutes":999}').autoConnectMinutes,
      180,
    );
    expect(
      Preferences.decode('{"autoConnectMinutes":1}').autoConnectMinutes,
      5,
    );
    expect(
      Preferences.decode('{"autoConnectMinutes":"bad"}').autoConnectMinutes,
      60,
    );
  });

  testWidgets(
    'Auto-connect starts FGS immediately when scooter is off, connects in background when powered on, and stops when timer expires',
    (tester) async {
      final p1 = Peripheral()
        ..locked = false
        ..charging = false
        ..battery = 81;
      final radio = ScriptedRadio(peripherals: [p1])
        ..failNextFgScans = 1
        ..failNextBgScans = 1;
      final n = WatchTestNotifications();
      var currentTime = DateTime(2026, 12, 24, 9, 0);
      final d = Dashboard(
        radio: radio,
        notifications: n,
        vault: _vault(
          stayConnected: false,
          alerts: false,
          autoConnect: true,
          autoConnectMinutes: 60,
        ),
        clock: () => currentTime,
        reconnectDelays: const [
          Duration(milliseconds: 100),
          Duration(milliseconds: 100),
        ],
        backgroundPollInterval: const Duration(seconds: 30),
      )..select = (_) async => null;

      await _start(tester, d);
      expect(d.monitoring, isTrue);
      expect(n.running, isTrue);
      expect(d.watchPhase, WatchPhase.searching);
      expect(n.notices.first.status, 'searching');
      expect(n.notices.first.title, 'Looking for scooter…');

      // Minimize app before scooter is powered on.
      d.background();
      await _drain(tester, ticks: 12);

      // Scooter powers on -> connects automatically read-only in background.
      expect(radio.bgScans, greaterThanOrEqualTo(2));
      expect(radio.connects, 1);
      expect(d.monitoring, isTrue);
      expect(d.watchPhase, WatchPhase.connected);
      expect(d.data?.locked, isFalse);
      expect(d.data?.battery, 81);
      expect(p1.writes, 0);
      expect(n.notices.last.status, 'connected');
      expect(n.notices.last.locked, isFalse);
      expect(n.notices.last.charging, isFalse);
      expect(n.notices.last.battery, 81);

      // Advance past 1h auto-connect limit -> disconnects cleanly.
      currentTime = currentTime.add(const Duration(minutes: 61));
      await tester.pump(const Duration(minutes: 60, seconds: 1));
      await _drain(tester, ticks: 4);

      expect(d.monitoring, isFalse);
      expect(n.running, isFalse);
      expect(p1.closed, isTrue);
    },
  );

  testWidgets(
    'unlocking a locked scooter hands off to Auto-connect in background with a fresh timer',
    (tester) async {
      final p1 = Peripheral()
        ..locked = true
        ..charging = false
        ..battery = 78;
      final radio = ScriptedRadio(peripherals: [p1]);
      final n = WatchTestNotifications();
      var currentTime = DateTime(2026, 12, 24, 10, 0);
      final d = Dashboard(
        radio: radio,
        notifications: n,
        vault: _vault(
          stayConnected: true,
          minutes: 30,
          alerts: false,
          autoConnect: true,
          autoConnectMinutes: 60,
        ),
        clock: () => currentTime,
        reconnectDelays: const [Duration(seconds: 10)],
        backgroundPollInterval: const Duration(seconds: 30),
      )..select = (_) async => null;

      await _start(tester, d);
      expect(d.data?.locked, isTrue);
      expect(d.lockWatchActive, isTrue);

      // Advance 20 minutes, then unlock motor.
      currentTime = currentTime.add(const Duration(minutes: 20));
      await d.run(desired: false);
      expect(d.data?.locked, isFalse);
      expect(d.lockWatchActive, isFalse);
      expect(d.autoConnectActive, isTrue);
      expect(d.autoConnectUntil, currentTime.add(const Duration(minutes: 60)));
      expect(n.notices.last.locked, isFalse);
      expect(n.notices.last.status, 'connected');

      // Minimize while riding -> stays connected.
      d.background();
      await tester.pump(const Duration(seconds: 6));
      expect(d.monitoring, isTrue);
      expect(p1.closed, isFalse);

      await d.release();
    },
  );

  testWidgets(
    'charging handoff clears auto-connect timer and stops immediately when reaching 90%',
    (tester) async {
      final p1 = Peripheral()
        ..locked = false
        ..charging = false
        ..battery = 85;
      final radio = ScriptedRadio(peripherals: [p1]);
      final n = WatchTestNotifications();
      final d = Dashboard(
        radio: radio,
        notifications: n,
        vault: _vault(
          stayConnected: false,
          alerts: true,
          autoConnect: true,
          autoConnectMinutes: 60,
        ),
        reconnectDelays: const [Duration(milliseconds: 80)],
        backgroundPollInterval: const Duration(milliseconds: 200),
      )..select = (_) async => null;

      await _start(tester, d);
      expect(d.autoConnectActive, isTrue);
      expect(d.autoConnectUntil, isNotNull);

      // Plug in charger while in background -> charging takes over & clears 1h window.
      d.background();
      p1.charging = true;
      await _drain(tester, ticks: 8);
      expect(d.monitoring, isTrue);
      expect(d.autoConnectUntil, isNull);
      expect(n.notices.last.charging, isTrue);
      expect(n.notices.last.battery, 85);

      // Reach 90% -> alert fires, stops immediately without waiting 1h!
      p1.battery = 90;
      await _drain(tester, ticks: 8);
      expect(n.alerts, [90]);
      expect(d.monitoring, isFalse);
      expect(n.running, isFalse);
      expect(p1.closed, isTrue);
      expect(radio.bgScans, 0);
    },
  );

  testWidgets(
    'after manual Disconnect in Settings, resuming app next day automatically reconnects without tapping Reconnect',
    (tester) async {
      final p1 = Peripheral()
        ..locked = false
        ..charging = false
        ..battery = 84;
      final p2 = Peripheral()
        ..locked = false
        ..charging = false
        ..battery = 83;
      final radio = ScriptedRadio(peripherals: [p1, p2]);
      final n = WatchTestNotifications();
      final d = Dashboard(
        radio: radio,
        notifications: n,
        vault: _vault(
          stayConnected: false,
          alerts: false,
          autoConnect: true,
          autoConnectMinutes: 60,
        ),
        reconnectDelays: const [Duration(milliseconds: 80)],
        backgroundPollInterval: const Duration(milliseconds: 200),
      )..select = (_) async => null;

      await _start(tester, d);
      expect(d.monitoring, isTrue);
      expect(d.canDisconnect, isTrue);

      await d.disconnect();
      expect(d.monitoring, isFalse);
      expect(d.canDisconnect, isFalse);
      expect(p1.closed, isTrue);

      // Next day: user leaves and reopens app (resume + checkOnResume).
      d.background();
      d.resume();
      final check = d.checkOnResume();
      await _drain(tester, ticks: 10);
      await check;

      expect(radio.connects, 2);
      expect(d.monitoring, isTrue);
      expect(d.data?.battery, 83);
      await d.release();
    },
  );

  testWidgets(
    'Settings shows Auto-connect in background (1h default, 3h max), surviveRecents toggle, and Disconnect button',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(390, 820);
      addTearDown(tester.view.reset);
      final vault = MemoryVault()..settings = '{}';
      final n = WatchTestNotifications();
      final d = Dashboard(vault: vault, notifications: n);
      await prepareTheme(tester, d);
      await tester.pumpWidget(ScooterApp(d));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Settings'));
      await tester.pumpAndSettle();

      final autoToggle = find.text('Auto-connect in background');
      await tester.scrollUntilVisible(
        autoToggle,
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.ensureVisible(autoToggle);
      await tester.pumpAndSettle();
      expect(find.text('Auto-connect limit'), findsNothing);

      await tester.tap(autoToggle);
      await tester.pumpAndSettle();
      expect(d.preferences.autoConnectInBackground, isTrue);
      expect(d.preferences.autoConnectMinutes, 60);
      expect(find.text('Auto-connect limit'), findsOneWidget);

      await tester.ensureVisible(find.text('3h'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('3h'));
      await tester.pumpAndSettle();
      expect(d.preferences.autoConnectMinutes, 180);

      // Disconnect button is inside Background connection (disabled when not connected).
      await tester.scrollUntilVisible(
        find.text('Not connected'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('Not connected'), findsOneWidget);

      final saved = await vault.preferences();
      expect(saved.autoConnectInBackground, isTrue);
      expect(saved.autoConnectMinutes, 180);
    },
  );

  testWidgets(
    'resume + checkOnResume after manual Disconnect does not race startWatch/stop (QA P1 regression)',
    (tester) async {
      final p1 = Peripheral()
        ..locked = true
        ..charging = false
        ..battery = 81;
      final p2 = Peripheral()
        ..locked = true
        ..charging = false
        ..battery = 81;
      final radio = ScriptedRadio(peripherals: [p1, p2]);
      final n = WatchTestNotifications()
        ..startDelay = const Duration(milliseconds: 25);
      final d = Dashboard(
        radio: radio,
        notifications: n,
        vault: _vault(
          stayConnected: false,
          alerts: false,
          autoConnect: true,
          autoConnectMinutes: 60,
        ),
        reconnectDelays: const [Duration(milliseconds: 80)],
        backgroundPollInterval: const Duration(milliseconds: 200),
      )..select = (_) async => null;

      await _start(tester, d);
      expect(d.monitoring, isTrue);
      expect(n.running, isTrue);

      await d.disconnect();
      expect(d.monitoring, isFalse);
      expect(n.running, isFalse);
      final stopsBefore = n.stops;

      // Exact real-life sequence: background -> resume() immediately followed by checkOnResume().
      d.background();
      await tester.pump(const Duration(seconds: 2));
      d.resume();
      final check = d.checkOnResume();
      await _drain(tester, ticks: 12);
      await check;

      expect(radio.connects, 2);
      expect(d.monitoring, isTrue);
      expect(n.running, isTrue);
      expect(n.stops, stopsBefore);
      await d.release();
    },
  );

  testWidgets(
    'run() marks busy synchronously before awaiting _syncWatch to prevent concurrent re-entrancy',
    (tester) async {
      final p1 = Peripheral()
        ..locked = false
        ..charging = false
        ..battery = 82;
      final radio = ScriptedRadio(peripherals: [p1]);
      final n = WatchTestNotifications()
        ..startDelay = const Duration(milliseconds: 50);
      final d = Dashboard(
        radio: radio,
        notifications: n,
        vault: _vault(
          stayConnected: false,
          alerts: false,
          autoConnect: true,
          autoConnectMinutes: 60,
        ),
      )..select = (_) async => null;

      final first = d.start();
      await tester.pump(const Duration(milliseconds: 10));
      expect(d.busy, isTrue);
      // Concurrent run() during startWatch await must be rejected cleanly.
      final second = d.run();
      await tester.pump(const Duration(seconds: 5));
      await Future.wait([first, second]);

      expect(radio.fgScans, 1);
      expect(radio.connects, 1);
      expect(d.monitoring, isTrue);
      await d.release();
    },
  );

  testWidgets(
    'next morning after 90% charging disconnect, resuming re-arms Auto-connect despite stale cached charging telemetry',
    (tester) async {
      final p1 = Peripheral()
        ..locked = false
        ..charging = true
        ..battery = 88;
      final p2 = Peripheral()
        ..locked = false
        ..charging = false
        ..battery = 90;
      final radio = ScriptedRadio(peripherals: [p1, p2]);
      final n = WatchTestNotifications();
      final d = Dashboard(
        radio: radio,
        notifications: n,
        vault: _vault(
          stayConnected: false,
          alerts: true,
          autoConnect: true,
          autoConnectMinutes: 60,
        ),
        reconnectDelays: const [Duration(milliseconds: 80)],
        backgroundPollInterval: const Duration(milliseconds: 200),
      )..select = (_) async => null;

      await _start(tester, d);
      d.background();
      p1.battery = 90;
      await _drain(tester, ticks: 8);

      // Reached 90% and disconnected cleanly; cached stats.charging is still true.
      expect(n.alerts, [90]);
      expect(d.monitoring, isFalse);
      expect(d.stats.charging, isTrue);

      // Next morning: scooter unplugged & powered off initially, user opens app.
      radio.failNextFgScans = 1;
      d.resume();
      final check = d.checkOnResume();
      await _drain(tester, ticks: 6);
      await check;

      expect(d.monitoring, isTrue);
      expect(n.running, isTrue);
      expect(d.autoConnectActive, isTrue);
      expect(n.notices.last.status, 'searching');
      expect(n.notices.last.charging, isFalse);
      expect(n.notices.last.locked, isNull);

      // Saving a preference while searching must not be killed by stale charging state.
      await d.savePreferences(
        Preferences(
          finish: Finish.night2,
          alerts: true,
          stayConnectedWhenLocked: true,
          autoConnectInBackground: true,
          autoConnectMinutes: 60,
        ),
      );
      expect(d.monitoring, isTrue);
      expect(d.autoConnectActive, isTrue);
      expect(d.lockWatchActive, isFalse);

      // Minimize while walking to scooter -> scooter powers on unplugged -> connects!
      d.background();
      await _drain(tester, ticks: 10);
      expect(radio.connects, 2);
      expect(d.monitoring, isTrue);
      expect(d.stats.charging, isFalse);
      expect(d.autoConnectActive, isTrue);
      await d.release();
    },
  );

  testWidgets(
    'enabling Stay connected when locked while already connected in foreground immediately arms lock watch',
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
        vault: _vault(stayConnected: false, alerts: false, autoConnect: false),
      )..select = (_) async => null;

      await _start(tester, d);
      expect(d.data?.locked, isTrue);
      expect(d.monitoring, isFalse);

      // Toggle stayConnectedWhenLocked ON while still connected in foreground.
      await d.savePreferences(
        const Preferences(
          finish: Finish.night2,
          alerts: false,
          stayConnectedWhenLocked: true,
          lockKeepAliveMinutes: 30,
        ),
      );
      expect(d.monitoring, isTrue);
      expect(d.lockWatchActive, isTrue);
      expect(n.running, isTrue);

      d.background();
      await tester.pump(const Duration(seconds: 6));
      expect(p1.closed, isFalse);
      await d.release();
    },
  );

  testWidgets(
    'WatchNotice reflects frontWheelLogo preference and updates live when toggled',
    (tester) async {
      final p1 = Peripheral()
        ..locked = false
        ..charging = false
        ..battery = 80;
      final radio = ScriptedRadio(peripherals: [p1]);
      final n = WatchTestNotifications();
      final d = Dashboard(
        radio: radio,
        notifications: n,
        vault: _vault(
          stayConnected: false,
          alerts: false,
          autoConnect: true,
          autoConnectMinutes: 60,
        ),
      )..select = (_) async => null;

      await _start(tester, d);
      expect(d.monitoring, isTrue);
      expect(n.notices.last.frontWheelLogo, isFalse);
      expect(n.notices.last.toMap()['frontWheelLogo'], isFalse);

      await d.savePreferences(
        const Preferences(
          finish: Finish.night2,
          alerts: false,
          autoConnectInBackground: true,
          autoConnectMinutes: 60,
          frontWheelLogo: true,
        ),
      );
      expect(n.notices.last.frontWheelLogo, isTrue);
      expect(n.notices.last.toMap()['frontWheelLogo'], isTrue);

      await d.release();
    },
  );

  testWidgets(
    'minimizing immediately during cold-launch connect finishes cleanly on the same BLE link without disconnect/reconnect',
    (tester) async {
      final p1 = Peripheral()
        ..locked = false
        ..charging = false
        ..battery = 82;
      final connectStarted = Completer<void>();
      final holdConnect = Completer<void>();
      final radio = ScriptedRadio(peripherals: [p1])
        ..connectStarted = connectStarted
        ..holdConnect = holdConnect;
      final n = WatchTestNotifications();
      final d = Dashboard(
        radio: radio,
        notifications: n,
        vault: _vault(
          stayConnected: false,
          alerts: false,
          autoConnect: true,
          autoConnectMinutes: 60,
        ),
        reconnectDelays: const [Duration(milliseconds: 80)],
        backgroundPollInterval: const Duration(seconds: 30),
      )..select = (_) async => null;

      final launching = d.start();
      await tester.pump(const Duration(milliseconds: 100));
      await connectStarted.future;

      // User immediately minimizes while connect() is still in flight.
      d.background();
      holdConnect.complete();
      radio.holdConnect = null;
      await _drain(tester, ticks: 12);
      await launching;

      // Connected once on the same link, telemetry populated, zero disconnect, zero bg reconnect scan!
      expect(radio.connects, 1);
      expect(radio.bgScans, 0);
      expect(p1.closed, isFalse);
      expect(d.monitoring, isTrue);
      expect(d.watchPhase, WatchPhase.connected);
      expect(d.data?.battery, 82);
      expect(n.notices.last.battery, 82);
      expect(n.notices.last.status, 'connected');

      await d.release();
    },
  );

  testWidgets(
    'tapping Lock motor and immediately minimizing keeps the same warm BLE link without disconnect/reconnect',
    (tester) async {
      for (final autoConnect in [true, false]) {
        final p1 = Peripheral()
          ..locked = false
          ..charging = false
          ..battery = 80;
        final radio = ScriptedRadio(peripherals: [p1]);
        final n = WatchTestNotifications();
        final d = Dashboard(
          radio: radio,
          notifications: n,
          vault: _vault(
            stayConnected: true,
            minutes: 30,
            alerts: false,
            autoConnect: autoConnect,
            autoConnectMinutes: 60,
          ),
          reconnectDelays: const [Duration(milliseconds: 80)],
          backgroundPollInterval: const Duration(seconds: 30),
        )..select = (_) async => null;

        await _start(tester, d);
        expect(radio.connects, 1);
        expect(d.data?.locked, isFalse);

        // Tap Lock motor, then minimize at the exact moment Locking motor… begins.
        var minimized = false;
        void onStage() {
          if (!minimized && d.progress == 'Locking motor…') {
            minimized = true;
            d.background();
          }
        }

        d.addListener(onStage);
        final locking = d.run(desired: true);
        await _drain(tester, ticks: 12);
        await locking;
        d.removeListener(onStage);

        expect(minimized, isTrue);
        expect(d.data?.locked, isTrue);
        expect(p1.closed, isFalse);
        expect(radio.connects, 1);
        expect(radio.bgScans, 0);
        expect(d.monitoring, isTrue);
        expect(d.lockWatchActive, isTrue);
        expect(n.running, isTrue);
        expect(n.notices.last.locked, isTrue);
        expect(n.notices.last.status, 'connected');
        await d.release();
      }
    },
  );

  testWidgets(
    'Lock + immediate minimize before writing() with slow FGS start locks, plays sound, and keeps FGS/BLE alive without disconnect',
    (tester) async {
      final sounds = _spyMotorSounds();
      final p1 = ControlledPeripheral()
        ..locked = false
        ..charging = false
        ..battery = 80;
      final radio = ScriptedRadio(peripherals: [p1]);
      final n = WatchTestNotifications();
      final d = Dashboard(
        radio: radio,
        notifications: n,
        vault: _vault(
          stayConnected: true,
          minutes: 30,
          alerts: false,
          autoConnect: false,
        ),
        reconnectDelays: const [Duration(milliseconds: 80)],
        backgroundPollInterval: const Duration(seconds: 30),
      )..select = (_) async => null;

      await _start(tester, d);
      expect(d.monitoring, isFalse);
      expect(n.running, isFalse);

      // Slow FGS startup + realistic BLE pre-write read latency.
      n.startDelay = const Duration(milliseconds: 180);
      p1.preWriteReadDelay = const Duration(milliseconds: 80);
      var minimized = false;
      var fgsStillStartingWhenBleReadRan = false;
      p1.onPreWriteRead = (_) {
        if (!minimized) {
          minimized = true;
          fgsStillStartingWhenBleReadRan = !n.running;
          d.background();
        }
      };

      final locking = d.run(desired: true);
      await _drain(tester, ticks: 12);
      await locking;

      expect(minimized, isTrue);
      expect(fgsStillStartingWhenBleReadRan, isTrue);
      expect(n.promptPermissionCalls, contains(false));
      expect(d.data?.locked, isTrue);
      expect(p1.writes, 1);
      expect(sounds, ['lock']);
      expect(p1.closed, isFalse);
      expect(radio.connects, 1);
      expect(radio.bgScans, 0);
      expect(d.monitoring, isTrue);
      expect(d.lockWatchActive, isTrue);
      expect(n.running, isTrue);
      expect(n.notices.last.title, 'Scooter locked · Ready');
      await d.release();
    },
    variant: TargetPlatformVariant.only(TargetPlatform.android),
  );

  testWidgets(
    'Unlock + immediate minimize before writing() unlocks, plays sound, and cleanly closes link when no watch remains',
    (tester) async {
      for (final autoConnect in [true, false]) {
        final sounds = _spyMotorSounds();
        final p1 = ControlledPeripheral()
          ..locked = true
          ..charging = false
          ..battery = 80;
        final radio = ScriptedRadio(peripherals: [p1]);
        final n = WatchTestNotifications();
        final d = Dashboard(
          radio: radio,
          notifications: n,
          vault: _vault(
            stayConnected: true,
            minutes: 30,
            alerts: false,
            autoConnect: autoConnect,
            autoConnectMinutes: 60,
          ),
          reconnectDelays: const [Duration(milliseconds: 80)],
          backgroundPollInterval: const Duration(seconds: 30),
        )..select = (_) async => null;

        await _start(tester, d);
        expect(d.monitoring, isTrue);
        expect(d.data?.locked, isTrue);

        p1.preWriteReadDelay = const Duration(milliseconds: 80);
        var minimized = false;
        p1.onPreWriteRead = (_) {
          if (!minimized) {
            minimized = true;
            d.background();
          }
        };

        final unlocking = d.run(desired: false);
        await _drain(tester, ticks: 12);
        await unlocking;

        expect(minimized, isTrue);
        expect(d.data?.locked, isFalse);
        expect(p1.writes, 1);
        expect(sounds, ['unlock']);
        expect(radio.connects, 1);
        expect(radio.bgScans, 0);
        if (autoConnect) {
          expect(p1.closed, isFalse);
          expect(d.monitoring, isTrue);
          expect(d.autoConnectActive, isTrue);
          expect(n.notices.last.locked, isFalse);
        } else {
          expect(d.monitoring, isFalse);
          expect(n.running, isFalse);
          expect(p1.closed, isTrue);
        }
        await d.release();
      }
    },
    variant: TargetPlatformVariant.only(TargetPlatform.android),
  );

  testWidgets(
    'minimizing between setLocked and confirmation readback still plays lock and unlock sounds',
    (tester) async {
      final sounds = _spyMotorSounds();
      final p1 = ControlledPeripheral()
        ..locked = false
        ..charging = false
        ..battery = 80;
      final radio = ScriptedRadio(peripherals: [p1]);
      final n = WatchTestNotifications();
      final d = Dashboard(
        radio: radio,
        notifications: n,
        vault: _vault(stayConnected: false, alerts: false, autoConnect: false),
        backgroundPollInterval: const Duration(seconds: 30),
      )..select = (_) async => null;

      await _start(tester, d);
      var minimized = false;
      p1.onPostWriteRead = () {
        if (!minimized) {
          minimized = true;
          d.background();
        }
      };

      final locking = d.run(desired: true);
      await _drain(tester, ticks: 8);
      await locking;

      expect(minimized, isTrue);
      expect(d.data?.locked, isTrue);
      expect(sounds, ['lock']);
      expect(p1.closed, isTrue);

      // Reconnect in foreground, then unlock and minimize during confirmation readback.
      final p2 = ControlledPeripheral()
        ..locked = true
        ..charging = false
        ..battery = 80;
      radio.peripherals.add(p2);
      d.resume();
      final resumed = d.checkOnResume();
      await _drain(tester, ticks: 12);
      await resumed;

      var minimizedUnlock = false;
      p2.onPostWriteRead = () {
        if (!minimizedUnlock) {
          minimizedUnlock = true;
          d.background();
        }
      };

      final unlocking = d.run(desired: false);
      await _drain(tester, ticks: 8);
      await unlocking;

      expect(minimizedUnlock, isTrue);
      expect(d.data?.locked, isFalse);
      expect(sounds, ['lock', 'unlock']);
      expect(p2.closed, isTrue);
      await d.release();
    },
    variant: TargetPlatformVariant.only(TargetPlatform.android),
  );

  testWidgets(
    'warm motor background grace expiry aborts write and preserves healthy warm link without reconnect',
    (tester) async {
      final sounds = _spyMotorSounds();
      final p1 = ControlledPeripheral()
        ..locked = true
        ..charging = false
        ..battery = 80;
      final radio = ScriptedRadio(peripherals: [p1]);
      final n = WatchTestNotifications();
      final d = Dashboard(
        radio: radio,
        notifications: n,
        vault: _vault(
          stayConnected: true,
          minutes: 30,
          alerts: false,
          autoConnect: false,
        ),
        backgroundPollInterval: const Duration(seconds: 30),
      )..select = (_) async => null;

      await _start(tester, d);
      expect(d.monitoring, isTrue);
      expect(d.data?.locked, isTrue);

      // Two pre-write reads at 600ms each = 1200ms > 1000ms grace, while each
      // individual read stays under Session.read's 1100ms timeout.
      p1.preWriteReadDelay = const Duration(milliseconds: 600);
      final unlocking = d.run(desired: false);
      d.background();
      await tester.pump(const Duration(milliseconds: 1500));
      await _drain(tester, ticks: 4);
      await unlocking;

      expect(p1.writes, 0);
      expect(d.data?.locked, isTrue);
      expect(sounds, isEmpty);
      expect(d.error, contains('interrupted'));
      expect(p1.closed, isFalse);
      expect(radio.connects, 1);
      expect(radio.bgScans, 0);
      expect(d.watchPhase, WatchPhase.connected);

      // Resuming immediately uses the same restored warm link.
      d.resume();
      p1.preWriteReadDelay = Duration.zero;
      final retry = d.run(desired: false);
      await _drain(tester, ticks: 8);
      await retry;

      expect(radio.connects, 1);
      expect(p1.writes, 1);
      expect(d.data?.locked, isFalse);
      expect(sounds, ['unlock']);
      await d.release();
    },
    variant: TargetPlatformVariant.only(TargetPlatform.android),
  );

  testWidgets(
    'cold motor session and warm-to-cold retry remain strictly foreground-only',
    (tester) async {
      // Part A: Cold session (_warm == null).
      final p1 = ControlledPeripheral()
        ..locked = false
        ..charging = false
        ..battery = 80;
      final holdConnect = Completer<void>();
      final connectStarted = Completer<void>();
      final radio = ScriptedRadio(peripherals: [p1]);
      final n = WatchTestNotifications();
      final d = Dashboard(
        radio: radio,
        notifications: n,
        vault: _vault(
          stayConnected: true,
          minutes: 30,
          alerts: false,
          autoConnect: false,
        ),
        backgroundPollInterval: const Duration(seconds: 30),
      )..select = (_) async => null;

      await _start(tester, d);
      await d.release();
      expect(d.monitoring, isFalse);

      radio.connectStarted = connectStarted;
      radio.holdConnect = holdConnect;
      final coldLock = d.run(desired: true);
      await tester.pump(const Duration(milliseconds: 50));
      await connectStarted.future;
      d.background();
      holdConnect.complete();
      radio.holdConnect = null;
      await _drain(tester, ticks: 8);
      await coldLock;

      expect(p1.writes, 0);
      expect(d.monitoring, isFalse);
      expect(n.running, isFalse);

      // Part B: Warm-to-cold retry when warm link is dead.
      final pWarm = ControlledPeripheral()
        ..locked = false
        ..charging = false
        ..battery = 80;
      final pRetry = ControlledPeripheral()
        ..locked = false
        ..charging = false
        ..battery = 80;
      final radio2 = ScriptedRadio(peripherals: [pWarm, pRetry]);
      final n2 = WatchTestNotifications();
      final d2 = Dashboard(
        radio: radio2,
        notifications: n2,
        vault: _vault(
          stayConnected: true,
          minutes: 30,
          alerts: false,
          autoConnect: false,
        ),
        backgroundPollInterval: const Duration(seconds: 30),
      )..select = (_) async => null;

      await _start(tester, d2);
      pWarm.closed = true;
      final retryStarted = Completer<void>();
      final holdRetry = Completer<void>();
      radio2.connectStarted = retryStarted;
      radio2.holdConnect = holdRetry;

      final retryLock = d2.run(desired: true);
      await tester.pump(const Duration(milliseconds: 50));
      await retryStarted.future;
      d2.background();
      holdRetry.complete();
      radio2.holdConnect = null;
      await _drain(tester, ticks: 8);
      await retryLock;

      expect(pRetry.writes, 0);
      expect(d2.error, contains('interrupted'));
      expect(d2.monitoring, isFalse);
      expect(n2.running, isFalse);
      await d2.release();
    },
  );

  testWidgets(
    'FGS Locking scooter notice never leaks on early failure or denied notification permission',
    (tester) async {
      // Part A: Denied notification permission (allowStart = false).
      final sounds = _spyMotorSounds();
      final p1 = ControlledPeripheral()
        ..locked = false
        ..charging = false
        ..battery = 80;
      final radio = ScriptedRadio(peripherals: [p1]);
      final n = WatchTestNotifications()..allowStart = false;
      final d = Dashboard(
        radio: radio,
        notifications: n,
        vault: _vault(
          stayConnected: true,
          minutes: 30,
          alerts: false,
          autoConnect: false,
        ),
        backgroundPollInterval: const Duration(seconds: 30),
      )..select = (_) async => null;

      await _start(tester, d);
      p1.preWriteReadDelay = const Duration(milliseconds: 60);
      var minimized = false;
      p1.onPreWriteRead = (_) {
        if (!minimized) {
          minimized = true;
          d.background();
        }
      };

      final locking = d.run(desired: true);
      await _drain(tester, ticks: 8);
      await locking;

      expect(p1.writes, 1);
      expect(sounds, ['lock']);
      expect(d.monitoring, isFalse);
      expect(n.running, isFalse);
      expect(p1.closed, isTrue);
      await d.release();

      // Part B: Early failure (Field.riding != 0) while FGS pre-start is in flight.
      final p2 = ControlledPeripheral()
        ..locked = false
        ..riding = true
        ..charging = false
        ..battery = 80;
      final radio2 = ScriptedRadio(peripherals: [p2]);
      final n2 = WatchTestNotifications()
        ..allowStart = true
        ..startDelay = const Duration(milliseconds: 100);
      final d2 = Dashboard(
        radio: radio2,
        notifications: n2,
        vault: _vault(
          stayConnected: true,
          minutes: 30,
          alerts: false,
          autoConnect: false,
        ),
        backgroundPollInterval: const Duration(seconds: 30),
      )..select = (_) async => null;

      await _start(tester, d2);
      final failedLock = d2.run(desired: true);
      await tester.pump(const Duration(milliseconds: 150));
      await _drain(tester, ticks: 4);
      await failedLock;

      expect(p2.writes, 0);
      expect(d2.monitoring, isFalse);
      expect(n2.running, isFalse);
      await d2.release();
    },
    variant: TargetPlatformVariant.only(TargetPlatform.android),
  );

  testWidgets(
    'quick swipe-and-return within motor grace completes lock and keeps warm link alive in foreground',
    (tester) async {
      final sounds = _spyMotorSounds();
      final p1 = ControlledPeripheral()
        ..locked = false
        ..charging = false
        ..battery = 80;
      final radio = ScriptedRadio(peripherals: [p1]);
      final n = WatchTestNotifications();
      final d = Dashboard(
        radio: radio,
        notifications: n,
        vault: _vault(stayConnected: false, alerts: false, autoConnect: false),
        backgroundPollInterval: const Duration(seconds: 30),
      )..select = (_) async => null;

      await _start(tester, d);
      p1.preWriteReadDelay = const Duration(milliseconds: 120);

      final locking = d.run(desired: true);
      await tester.pump(const Duration(milliseconds: 40));
      d.background();
      await tester.pump(const Duration(milliseconds: 50));
      d.resume();
      await _drain(tester, ticks: 8);
      await locking;

      expect(d.data?.locked, isTrue);
      expect(p1.writes, 1);
      expect(sounds, ['lock']);
      expect(p1.closed, isFalse);
      await d.release();
    },
    variant: TargetPlatformVariant.only(TargetPlatform.android),
  );

  testWidgets(
    'warm BLE link drop during motor background grace preserves active lock watch and auto-reconnects read-only',
    (tester) async {
      final p1 = ControlledPeripheral()
        ..locked = true
        ..charging = false
        ..battery = 80;
      final p2 = ControlledPeripheral()
        ..locked = true
        ..charging = false
        ..battery = 79;
      final radio = ScriptedRadio(peripherals: [p1, p2]);
      final n = WatchTestNotifications();
      final d = Dashboard(
        radio: radio,
        notifications: n,
        vault: _vault(
          stayConnected: true,
          minutes: 30,
          alerts: false,
          autoConnect: false,
        ),
        reconnectDelays: const [Duration(milliseconds: 80)],
        backgroundPollInterval: const Duration(seconds: 30),
      )..select = (_) async => null;

      await _start(tester, d);
      expect(d.monitoring, isTrue);
      expect(d.lockWatchActive, isTrue);

      p1.preWriteReadDelay = const Duration(milliseconds: 80);
      var dropped = false;
      p1.onPreWriteRead = (_) {
        if (!dropped) {
          dropped = true;
          d.background();
          unawaited(p1.close());
        }
      };

      final unlocking = d.run(desired: false);
      await _drain(tester, ticks: 14);
      await unlocking;

      expect(dropped, isTrue);
      expect(p1.writes, 0);
      expect(p2.writes, 0);
      expect(d.monitoring, isTrue);
      expect(d.lockWatchActive, isTrue);
      expect(n.running, isTrue);
      expect(radio.bgScans, greaterThanOrEqualTo(1));
      expect(radio.connects, 2);
      expect(d.watchPhase, WatchPhase.connected);
      expect(d.data?.locked, isTrue);
      expect(d.data?.battery, 79);
      await d.release();
    },
  );
}
