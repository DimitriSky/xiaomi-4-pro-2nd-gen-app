import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:scooter_key/charging.dart';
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

void main() {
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
      final d = Dashboard(radio: radio, notifications: n, vault: MemoryVault())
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
      final d = Dashboard(radio: radio, vault: MemoryVault())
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
      final vault = MemoryVault()
        ..saved = Profile('local-test-1234', fixtureOwner);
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

  testWidgets(
    'a motor request interrupts polling without reconnecting or sending a duplicate',
    (tester) async {
      final radio = FakeRadio();
      final n = TestNotifications();
      final vault = MemoryVault()..settings = '{"alerts":false}';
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
      final vault = MemoryVault()
        ..saved = Profile('local-test-1234', fixtureOwner);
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
      final vault = MemoryVault()
        ..saved = Profile('local-test-1234', fixtureOwner);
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

  testWidgets('settings validate, save and restore range, controls and alert', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 820);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    final vault = MemoryVault();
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
    await tester.enterText(find.byType(TextField), '0');
    expect(find.text('Save settings'), findsNothing);
    expect(d.preferences.divider, 2);
    await tester.pumpAndSettle();
    expect(find.textContaining('greater than zero'), findsOneWidget);
    await tester.enterText(find.byType(TextField), '2,5');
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
    await tester.ensureVisible(find.text('90% charge alert'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('90% charge alert'));
    final details = find.text('Show battery details on dashboard');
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
