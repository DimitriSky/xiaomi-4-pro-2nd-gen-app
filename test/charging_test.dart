import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:scooter_key/bluetooth.dart' show ScanRequest, DiscoveredScooter;
import 'package:scooter_key/charging.dart';
import 'package:scooter_key/appearance.dart';
import 'package:scooter_key/feedback.dart';
import 'package:scooter_key/main.dart';
import 'package:scooter_key/glass.dart';
import 'package:scooter_key/protocol.dart';
import 'package:scooter_key/scooter.dart';
import 'package:scooter_key/unlock_slider.dart';

import 'session_test.dart'
    show FakeRadio, MemoryVault, Peripheral, fixtureOwner;

class ReconnectRadio extends FakeRadio {
  final next = Peripheral()..battery = 75;

  @override
  Future<Peripheral> connect(String id) async {
    if (scans == 1) return peripheral;
    expectSync(peripheral.closed, isTrue);
    return next;
  }
}

class PausedScanRadio extends ReconnectRadio {
  final discovered = Completer<void>();
  @override
  Future<DiscoveredScooter> findScooter(ScanRequest request) async {
    final id = await super.findScooter(request);
    if (scans == 2) await request.token.untilCancelled(discovered.future);
    return id;
  }
}

class TestNotifications extends ChargeNotifications {
  bool running = false;
  final levels = <int>[];

  @override
  Future<bool> start() async => running = true;

  @override
  Future<void> stop() async {
    running = false;
  }

  @override
  Future<void> alert(int level) async {
    levels.add(level);
  }
}

/// Motor and charging flows on the first glass theme. The same flows run on
/// Glass v2 in glass2_test.
MemoryVault classic() =>
    MemoryVault()..settings = '{"finish":"dark","look":3,"showBattery":true}';

void main() {
  setUpAll(loadGlass);
  test('reject invalid fields and preserve signed charging measurements', () {
    final stats = ChargeStats.decode({
      Field.charging: [2],
      Field.health: [101],
      Field.cycles: [0, 1],
      Field.voltage: [0, 0, 128, 127],
      Field.current: [0, 0, 200, 194],
      Field.power: [0],
    });
    expect(stats.charging, isNull);
    expect(stats.health, isNull);
    expect(stats.cycles, isNull);
    expect(stats.voltage, isNull);
    expect(stats.current, -1);
    expect(stats.watts, isNull);
    expect(Preferences.decode('{"divider":0}').divider, 2);
  });

  test('alert once per charge at or above 90%, including skipped samples', () {
    final a = ChargeAlert();
    expect(a.observe(false, 95), isFalse);
    expect(a.observe(null, 95), isFalse);
    expect(a.observe(true, 89), isFalse);
    expect(a.observe(true, 91), isTrue);
    expect(a.observe(null, null), isFalse);
    expect(a.observe(true, 92), isFalse);
    expect(a.observe(false, 92), isFalse);
    expect(a.observe(true, 90), isTrue);
  });

  testWidgets(
    'live monitor reads on the same link, alerts and disconnects in background',
    (tester) async {
      final radio = FakeRadio();
      final n = TestNotifications();
      final d = Dashboard(radio: radio, notifications: n, vault: classic())
        ..select = (_) async => null;
      await d.start();
      final pair = d.run(setup: fixtureOwner);
      await tester.pump(const Duration(seconds: 5));
      await pair;
      expect(d.error, isNull);
      expect(d.range, 30.25);
      expect(d.stats.voltage, 50);
      expect(d.stats.cycles, 42);
      expect(d.stats.health, 97);
      expect(d.stats.watts, -40);
      expect(n.running, isTrue);
      d.background();
      radio.peripheral.battery = 90;
      await d.run(desired: true);
      await tester.pump(const Duration(seconds: 17));
      expect(d.data?.battery, 90);
      expect(d.chargeReached, isTrue);
      expect(n.levels, [90]);
      expect(n.running, isFalse);
      expect(radio.scans, 1);
      expect(radio.peripheral.writes, 0);
      expect(radio.peripheral.closed, isTrue);
      await d.release();
    },
  );

  testWidgets(
    'a brief app switch keeps the session but blocks actions, then releases at five seconds',
    (tester) async {
      final radio = FakeRadio();
      final d = Dashboard(radio: radio, vault: classic())
        ..select = (_) async => null;
      await d.start();
      final pair = d.run(setup: fixtureOwner);
      await tester.pump(const Duration(seconds: 4));
      await pair;
      d.background();
      final reads = radio.peripheral.readTransfers;
      await d.run(desired: true);
      await tester.pump(const Duration(seconds: 4));
      expect(radio.peripheral.readTransfers, reads);
      expect(radio.peripheral.writes, 0);
      d.resume();
      final read = d.checkOnResume();
      await tester.pump(const Duration(seconds: 2));
      await read;
      expect(radio.scans, 1);
      expect(radio.peripheral.closed, isFalse);
      d.background();
      await tester.pump(const Duration(seconds: 6));
      expect(radio.peripheral.closed, isTrue);
    },
  );

  testWidgets(
    'quick return reuses the link, Reconnect explicitly replaces it once without writing',
    (tester) async {
      final vault = classic()..saved = Profile('local-test-1234', fixtureOwner);
      final radio = ReconnectRadio();
      final d = Dashboard(vault: vault, radio: radio);
      await tester.pumpWidget(ScooterApp(d));
      await tester.pumpAndSettle();
      expect(d.data?.locked, isFalse);
      await tester.ensureVisible(find.byTooltip('Reconnect'));
      final state = tester.binding.handleAppLifecycleStateChanged;
      state(AppLifecycleState.paused);
      await tester.pump(const Duration(seconds: 4));
      radio.peripheral.locked = true;
      state(AppLifecycleState.resumed);
      expect(d.busy, isFalse);
      await tester.pumpAndSettle();
      expect(d.data?.locked, isTrue);
      expect(radio.scans, 1);
      expect(radio.peripheral.closed, isFalse);
      await tester.tap(find.byTooltip('Reconnect'));
      await tester.pump();
      expect(d.busy, isTrue);
      expect(find.text('Unlocking…'), findsNothing);
      expect(find.text('Reading status…'), findsNothing);
      expect(find.text(d.progress!), findsNWidgets(2));
      expect(
        tester.widget<GlassButton>(find.byType(GlassButton)).onPressed,
        isNull,
      );
      await tester.tap(find.byTooltip('Reconnect'));
      await tester.pump();
      await d.reconnect();
      await tester.pumpAndSettle();
      expect(d.error, isNull);
      expect(d.data?.battery, 75);
      expect(d.data?.locked, isFalse);
      expect(radio.scans, 2);
      expect(radio.peripheral.closed, isTrue);
      expect(radio.next.closed, isFalse);
      expect(radio.peripheral.writes + radio.next.writes, 0);
      await d.release();
    },
  );

  for (final duringPause in [true, false]) {
    testWidgets(
      'Full reconnect survives a quick switch when the scooter appears ${duringPause ? "during" : "after"} pause',
      (tester) async {
        final radio = PausedScanRadio();
        final vault = classic()
          ..saved = Profile('local-test-1234', fixtureOwner);
        final d = Dashboard(vault: vault, radio: radio);
        await tester.pumpWidget(ScooterApp(d));
        await tester.pumpAndSettle();
        await tester.ensureVisible(find.byTooltip('Reconnect'));
        await tester.tap(find.byTooltip('Reconnect'));
        await tester.pump(const Duration(milliseconds: 150));
        expect(d.progress, 'Looking for your scooter…');
        expect(radio.scans, 2);
        final state = tester.binding.handleAppLifecycleStateChanged;
        state(AppLifecycleState.paused);
        if (duringPause) radio.discovered.complete();
        await tester.pump(const Duration(seconds: 1));
        expect(radio.next.pub, isEmpty);
        state(AppLifecycleState.resumed);
        if (!duringPause) radio.discovered.complete();
        await tester.pumpAndSettle();
        expect(d.error, isNull);
        expect(radio.scans, 2);
        expect(radio.peripheral.closed, isTrue);
        expect(radio.next.closed, isFalse);
        expect(d.data?.battery, 75);
        expect(radio.next.writes + radio.peripheral.writes, 0);
        await d.release();
      },
    );
  }

  testWidgets(
    'A backgrounded motor request never resumes writing, even on a quick return',
    (tester) async {
      final radio = PausedScanRadio();
      final vault = classic()..saved = Profile('local-test-1234', fixtureOwner);
      final d = Dashboard(vault: vault, radio: radio);
      await tester.pumpWidget(ScooterApp(d));
      await tester.pumpAndSettle();
      await d.release();
      final lock = d.run(desired: true);
      await tester.pump(const Duration(milliseconds: 100));
      expect(d.progress, 'Looking for your scooter…');
      d.background();
      d.resume();
      radio.discovered.complete();
      await tester.pumpAndSettle();
      await lock;
      expect(radio.next.pub, isEmpty);
      expect(radio.next.writes + radio.peripheral.writes, 0);
      expect(d.error, contains('interrupted'));
      await d.release();
    },
  );

  testWidgets('Paused reconnect expires and starts fresh on a late return', (
    tester,
  ) async {
    final radio = PausedScanRadio();
    final vault = classic()..saved = Profile('local-test-1234', fixtureOwner);
    final d = Dashboard(vault: vault, radio: radio);
    await tester.pumpWidget(ScooterApp(d));
    await tester.pumpAndSettle();
    final reconnect = d.reconnect();
    await tester.pump(const Duration(milliseconds: 200));
    d.background();
    radio.discovered.complete();
    await tester.pump(const Duration(seconds: 6));
    await reconnect;
    expect(d.busy, isFalse);
    expect(radio.next.pub, isEmpty);
    expect(radio.scans, 2);
    d.resume();
    final status = d.checkOnResume();
    await tester.pumpAndSettle();
    await status;
    expect(d.error, isNull);
    expect(radio.scans, 3);
    expect(d.data?.battery, 75);
    expect(radio.next.writes + radio.peripheral.writes, 0);
    await d.release();
  });

  testWidgets(
    'Unlock shows a moving reflection and the motor stage instead of a spinner',
    (tester) async {
      final radio = FakeRadio();
      radio.peripheral.locked = true;
      final vault = classic()..saved = Profile('local-test-1234', fixtureOwner);
      final d = Dashboard(vault: vault, radio: radio);
      await tester.pumpWidget(ScooterApp(d));
      await tester.pumpAndSettle();
      radio.peripheral.dropFirstReadReply = true;
      final unlock = d.run(desired: false);
      await tester.pump();
      expect(d.busy, isTrue);
      expect(find.byType(CircularProgressIndicator), findsNothing);
      expect(find.text(d.progress!), findsNWidgets(2));
      GlassLens handle() => tester
          .widgetList<CustomPaint>(find.byType(CustomPaint))
          .map((p) => p.painter)
          .whereType<GlassLens>()
          .singleWhere((p) => p.slider);
      expect(handle().scanning, isTrue);
      final before = handle().pose.phase;
      await tester.pump(const Duration(milliseconds: 45));
      expect(handle().pose.phase, greaterThan(before));
      await tester.pumpAndSettle();
      await unlock;
      expect(d.data?.locked, isFalse);
      expect(radio.peripheral.writes, 1);
      await d.release();
    },
  );

  testWidgets(
    'a motor request interrupts polling without reconnecting or sending a duplicate',
    (tester) async {
      final radio = FakeRadio();
      final n = TestNotifications();
      final vault = classic()
        ..settings =
            '{"alerts":false,"finish":"dark","look":3,"showBattery":true}';
      final d = Dashboard(radio: radio, notifications: n, vault: vault)
        ..select = (_) async => null;
      await d.start();
      final pair = d.run(setup: fixtureOwner);
      await tester.pump(const Duration(seconds: 5));
      await pair;
      expect(n.running, isFalse);
      radio.peripheral.battery = 91;
      final reads = radio.peripheral.readTransfers;
      // Advance to the first in-flight read without depending on login timings.
      await tester.pump(const Duration(seconds: 10));
      for (var i = 0; i < 100 && radio.peripheral.readTransfers == reads; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      expect(radio.peripheral.readTransfers, greaterThan(reads));
      final lock = d.run(desired: true);
      await d.run(desired: false);
      await tester.pump(const Duration(seconds: 2));
      await lock;
      expect(d.error, isNull);
      expect(d.data?.locked, isTrue);
      expect(radio.scans, 1);
      expect(radio.peripheral.writes, 1);
      await tester.pump(const Duration(seconds: 16));
      expect(d.data?.battery, 91);
      expect(n.levels, isEmpty);
      await d.release();
    },
  );

  testWidgets(
    'reconnect through the glass button returns to a verified motor state',
    (tester) async {
      final vault = classic()..saved = Profile('local-test-1234', fixtureOwner);
      final radio = FakeRadio();
      final d = Dashboard(vault: vault, radio: radio);
      await tester.pumpWidget(ScooterApp(d));
      await tester.pumpAndSettle();
      expect(d.data?.locked, isFalse);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await tester.pump(const Duration(seconds: 7));
      expect(radio.peripheral.closed, isTrue);
      radio.peripheral
        ..closed = false
        ..pub.clear()
        ..reject = true;
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(radio.scans, 2);
      expect(find.widgetWithText(GlassButton, 'Reconnect'), findsOneWidget);
      radio.peripheral
        ..reject = false
        ..closed = false
        ..pub.clear();
      await tester.ensureVisible(find.text('Reconnect'));
      await tester.tap(find.text('Reconnect'));
      await tester.pumpAndSettle();
      expect(d.error, isNull);
      expect(radio.scans, 3);
      expect(find.widgetWithText(GlassButton, 'Lock motor'), findsOneWidget);
      expect(radio.peripheral.writes, 0);
      await d.release();
    },
  );

  testWidgets(
    'motor sounds require a verified change and the title stays put during a command',
    variant: TargetPlatformVariant.only(TargetPlatform.android),
    (tester) async {
      const channel = MethodChannel('scooter/feedback');
      final sounds = <String>[];
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (
        call,
      ) async {
        if (call.method == 'sound') {
          sounds.add((call.arguments as Map)['kind'] as String);
        }
        return null;
      });
      final radio = ReconnectRadio();
      final vault = classic()..saved = Profile('local-test-1234', fixtureOwner);
      final d = Dashboard(radio: radio, vault: vault);
      await tester.pumpWidget(ScooterApp(d));
      await tester.pumpAndSettle();
      final before = tester.getTopLeft(find.text('Unlocked'));
      final reconnect = d.reconnect();
      await tester.pumpAndSettle();
      await reconnect;
      expect(sounds, isEmpty);
      expect(radio.scans, 2);
      expect(d.error, isNull);
      expect(d.data?.locked, isFalse);
      radio.next.dropFirstReadReply = true;
      final lock = d.run(desired: true);
      await tester.pump();
      expect(d.busy, isTrue);
      expect(find.text('Working…'), findsNothing);
      expect(tester.getTopLeft(find.text('Unlocked')), before);
      expect(sounds, isEmpty);
      await tester.pump(const Duration(seconds: 2));
      await lock;
      await tester.pumpAndSettle();
      expect(sounds, ['lock']);
      expect(tester.getTopLeft(find.text('Locked')), before);
      await d.run(desired: true);
      expect(sounds, ['lock']);
      await d.run(desired: false);
      expect(sounds, ['lock', 'unlock']);
      radio.next.dropWriteReply = true;
      await d.run(desired: true);
      expect(d.error, contains('unconfirmed'));
      expect(sounds, ['lock', 'unlock']);
      await d.release();
    },
  );

  testWidgets(
    'Key settings pushes over Settings and returns without dropping the BLE link',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(390, 820);
      addTearDown(tester.view.reset);
      final vault = classic()..saved = Profile('local-test-1234', fixtureOwner);
      final radio = FakeRadio();
      final d = Dashboard(vault: vault, radio: radio);
      await tester.pumpWidget(ScooterApp(d));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Settings'));
      await tester.pumpAndSettle();
      final key = find.text('Key settings');
      await tester.scrollUntilVisible(
        key,
        180,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      final position = tester.getTopLeft(key);
      await tester.tap(key);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 120));
      expect(find.text('Settings'), findsOneWidget);
      expect(find.text('ScooterKey'), findsNothing);
      await tester.pumpAndSettle();
      expect(find.text('Replace key'), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.text('Settings'), findsOneWidget);
      expect(tester.getTopLeft(key), position);
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(radio.scans, 1);
      expect(radio.peripheral.closed, isFalse);
      expect(radio.peripheral.writes, 0);
      await d.release();
    },
  );

  for (final glass in [true, false]) {
    testWidgets(
      'Reconnect displaces an active poll and repeated taps open one fresh session, glass=$glass',
      (tester) async {
        final vault = classic()
          ..saved = Profile('local-test-1234', fixtureOwner)
          ..settings = Preferences(
            finish: Finish.dark,
            glass: glass,
            alerts: false,
          ).encode();
        final radio = ReconnectRadio();
        final d = Dashboard(vault: vault, radio: radio);
        await tester.pumpWidget(ScooterApp(d));
        await tester.pumpAndSettle();
        final old = radio.peripheral;
        final initialReads = old.readTransfers;
        await tester.ensureVisible(find.byTooltip('Reconnect'));
        for (var i = 0; i < 100 && old.readTransfers == initialReads; i++) {
          await tester.pump(const Duration(milliseconds: 50));
        }
        expect(old.readTransfers, greaterThan(initialReads));
        await tester.tap(find.byTooltip('Reconnect'));
        await tester.tap(find.byTooltip('Reconnect'));
        await tester.pump();
        expect(d.busy, isTrue);
        expect(find.text(d.progress!), findsNWidgets(2));
        await tester.pumpAndSettle();
        expect(radio.scans, 2);
        expect(old.closed, isTrue);
        expect(radio.next.closed, isFalse);
        expect(d.data?.battery, 75);
        expect(d.error, isNull);
        expect(old.writes + radio.next.writes, 0);
        await d.release();
      },
    );
  }

  testWidgets(
    'theme, toggles, divider, previews and back give one haptic per tap',
    variant: TargetPlatformVariant.only(TargetPlatform.android),
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(390, 820);
      addTearDown(tester.view.reset);
      final messenger = tester.binding.defaultBinaryMessenger;
      const feedback = MethodChannel('scooter/feedback');
      final sounds = <String>[];
      var pulses = 0;
      messenger.setMockMethodCallHandler(feedback, (call) async {
        if (call.method == 'sound') {
          sounds.add((call.arguments as Map)['kind'] as String);
        }
        return null;
      });
      messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'HapticFeedback.vibrate') pulses++;
        return null;
      });
      addTearDown(() {
        messenger.setMockMethodCallHandler(feedback, null);
        messenger.setMockMethodCallHandler(SystemChannels.platform, null);
      });
      final vault = classic()
        ..settings =
            '{"divider":1.25,"finish":"dark","look":3,"showBattery":true}';
      final d = Dashboard(vault: vault);
      await tester.pumpWidget(ScooterApp(d));
      await tester.pumpAndSettle();
      expect(d.preferences.finish, Finish.dark);
      expect(d.preferences.motorSound, MotorSound.metal);
      Future<void> tap(Finder target) async {
        final before = pulses;
        await tester.ensureVisible(target);
        await tester.pumpAndSettle();
        await tester.tap(target);
        await tester.pumpAndSettle();
        expect(pulses, before + 1, reason: target.toString());
      }

      await tap(find.byTooltip('Settings'));
      await tap(find.byTooltip('Increase divider'));
      expect(d.preferences.divider, 1.3);
      await tester.ensureVisible(find.text('Light glass'));
      await tester.pumpAndSettle();
      await tap(find.text('Light glass'));
      await tap(find.text('Blue light on Lock'));
      await tap(find.text('Green light on Unlock'));
      await tap(find.text('Glass controls'));
      final count = pulses;
      await tester.tap(find.text('Green light on Unlock'));
      await tester.pumpAndSettle();
      expect(pulses, count);
      await tester.scrollUntilVisible(
        find.text('Play unlock'),
        170,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      sounds.clear();
      await tap(find.text('Play lock'));
      await tap(find.text('Play unlock'));
      await tap(find.text('Deep clunk'));
      await tap(find.text('Play lock'));
      await tap(find.text('Play unlock'));
      // Choosing a sound plays it once, in place of the click.
      expect(sounds, [
        'lock',
        'unlock',
        'deep_lock',
        'deep_lock',
        'deep_unlock',
      ]);
      expect(d.data, isNull);
      await tap(find.byType(BackButton));
      final saved = await vault.preferences();
      expect(saved.finish, Finish.light);
      expect(saved.glass, isFalse);
      expect(saved.motorSound, MotorSound.deep);
    },
  );

  testWidgets('settings validate, save and restore range, controls and alert', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 820);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    final vault = classic();
    final d = Dashboard(vault: vault);
    await tester.pumpWidget(ScooterApp(d));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Try demo mode'));
    await tester.pumpAndSettle();
    expect(d.range, 19.1);
    expect(
      tester.widget<UnlockSlider>(find.byType(UnlockSlider)).glass,
      isTrue,
    );
    await tester.tap(find.byTooltip('Settings'));
    await tester.pumpAndSettle();
    expect(find.byType(TextField), findsNothing);
    expect(find.text('Save settings'), findsNothing);
    expect(d.preferences.divider, 2);
    expect(find.text('19.1 km'), findsOneWidget);
    await tester.tap(find.byTooltip('Decrease divider'));
    await tester.pumpAndSettle();
    expect(d.preferences.divider, 1.9);
    await tester.tap(find.text('Reset'));
    await tester.pumpAndSettle();
    expect(d.preferences.divider, 2);
    for (var i = 0; i < 5; i++) {
      await tester.tap(find.byTooltip('Increase divider'));
      await tester.pump();
    }
    await tester.pumpAndSettle();
    expect(find.text('15.3 km'), findsOneWidget);
    expect(find.text('Appearance'), findsOneWidget);
    expect(d.preferences.lockLight && d.preferences.unlockLight, isTrue);
    await tester.tap(find.text('Blue light on Lock'));
    await tester.pumpAndSettle();
    expect(d.preferences.lockLight, isFalse);
    expect(d.preferences.unlockLight, isTrue);
    await tester.tap(find.text('Green light on Unlock'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Glass controls'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('90% charge alert'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('90% charge alert'));
    final details = find.text('Show battery details on dashboard');
    await tester.scrollUntilVisible(
      details,
      -200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.ensureVisible(details);
    await tester.pumpAndSettle();
    await tester.tap(details);
    await tester.pumpAndSettle();
    expect(find.text('Voltage'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.text('Voltage'), findsNothing);
    expect(d.range, closeTo(15.28, .001));
    expect(d.data?.total, 624.1);
    expect(
      tester.widget<UnlockSlider>(find.byType(UnlockSlider)).glass,
      isFalse,
    );
    final track = tester.getRect(find.byType(UnlockSlider));
    await tester.dragFrom(
      Offset(track.left + 32, track.center.dy),
      Offset(track.width - 64, 0),
    );
    await tester.pumpAndSettle();
    expect(find.byType(GlassButton), findsNothing);
    await tester.tap(find.text('Lock motor'));
    await tester.pumpAndSettle();
    expect(d.data?.locked, isTrue);
    final restored = Dashboard(vault: vault);
    await restored.start();
    expect(restored.preferences.divider, 2.5);
    expect(restored.preferences.glass, isFalse);
    expect(restored.preferences.lockLight, isFalse);
    expect(restored.preferences.unlockLight, isFalse);
    expect(restored.preferences.alerts, isFalse);
    expect(restored.preferences.showBattery, isFalse);
    await tester.tap(find.byTooltip('Settings'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Cycles'));
    await tester.pumpAndSettle();
    for (final metric in ['Voltage', 'Current', 'Power', 'Health', 'Cycles']) {
      expect(find.text(metric), findsOneWidget);
    }
  });
}
