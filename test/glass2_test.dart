import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:scooter_key/appearance.dart';
import 'package:scooter_key/feedback.dart';
import 'package:scooter_key/glass.dart';
import 'package:scooter_key/glass2/latch.dart';
import 'package:scooter_key/glass2/stage.dart';
import 'package:scooter_key/main.dart';
import 'package:scooter_key/scooter.dart';
import 'package:scooter_key/unlock_slider.dart';

import 'session_test.dart' show FakeRadio, MemoryVault, fixtureOwner;

/// Set SCOOTER_PREVIEW to a folder to write the pictures used in the docs.
final preview = Platform.environment['SCOOTER_PREVIEW'];

Future<void> loadFonts() async {
  final root = Platform.environment['FLUTTER_ROOT'];
  for (final (family, path) in [
    ('Mona Sans', 'assets/fonts/MonaSans.ttf'),
    (
      'Roboto',
      '$root/engine/src/flutter/txt/third_party/fonts/Roboto-Regular.ttf',
    ),
    (
      'MaterialIcons',
      '$root/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf',
    ),
  ]) {
    final file = File(path);
    if (!file.existsSync()) continue;
    final loader = FontLoader(family)
      ..addFont(Future.value(ByteData.sublistView(file.readAsBytesSync())));
    await loader.load();
  }
}

void main() {
  setUpAll(() async {
    await loadGlass();
    await loadFonts();
  });

  late Dashboard d;
  final frame = GlobalKey();
  Future<void> open(
    WidgetTester tester, {
    Size size = const Size(384, 832),
    String settings = '{}',
    double scale = 1,
  }) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = size;
    tester.view.viewPadding = size.height > 700
        ? const FakeViewPadding(top: 34, bottom: 16)
        : FakeViewPadding.zero;
    tester.view.padding = tester.view.viewPadding;
    tester.platformDispatcher.textScaleFactorTestValue = scale;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    d = Dashboard(vault: MemoryVault()..settings = settings);
    await tester.pumpWidget(RepaintBoundary(key: frame, child: ScooterApp(d)));
    await tester.pumpAndSettle();
  }

  Future<void> shoot(WidgetTester tester, String name) async {
    if (preview == null) return;
    await tester.runAsync(() async {
      final image =
          await (frame.currentContext!.findRenderObject()
                  as RenderRepaintBoundary)
              .toImage(pixelRatio: 2);
      final png = await image.toByteData(format: ui.ImageByteFormat.png);
      await File('$preview/$name.png').writeAsBytes(png!.buffer.asUint8List());
      image.dispose();
    });
  }

  Future<void> demo(WidgetTester tester) async {
    await tester.ensureVisible(find.text('Try demo mode'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Try demo mode'));
    await tester.pumpAndSettle();
  }

  StageState stage(WidgetTester tester) => tester.state(find.byType(Stage));

  for (final (mode, look) in [('night', 'night2'), ('day', 'day2')]) {
    testWidgets('pictures of Glass v2 by $mode', (tester) async {
      await open(tester, settings: '{"finish":"$look","look":2}');
      expect(tester.takeException(), isNull);
      await shoot(tester, 'v2-$mode-welcome');
      await demo(tester);
      await shoot(tester, 'v2-$mode-locked');
      final bar = tester.getRect(find.byType(Latch));
      final slide = await tester.startGesture(
        Offset(bar.left + 42, bar.center.dy),
      );
      for (var i = 0; i < 8; i++) {
        await slide.moveBy(const Offset(17, 0));
        await tester.pump(const Duration(milliseconds: 24));
      }
      await shoot(tester, 'v2-$mode-slide');
      await slide.moveBy(const Offset(110, 0));
      await tester.pump(const Duration(milliseconds: 30));
      await slide.up();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 260));
      await shoot(tester, 'v2-$mode-confirm');
      await tester.pumpAndSettle();
      await shoot(tester, 'v2-$mode-unlocked');
      await tester.tap(find.byTooltip('Settings'));
      await tester.pumpAndSettle();
      await shoot(tester, 'v2-$mode-settings');
      expect(tester.takeException(), isNull);
    });
  }

  const night = '{"finish":"night2","look":2}';
  Finder latch() => find.byType(Latch);
  String? label(WidgetTester tester) =>
      tester.getSemantics(latch()).getSemanticsData().label;

  test('saved themes survive, the first glass theme moves to v2 once', () {
    Finish read(String s) => Preferences.decode(s).finish;
    expect(read('{}'), Finish.night2);
    expect(read('{"finish":"dark"}'), Finish.night2);
    expect(read('{"finish":"light"}'), Finish.day2);
    expect(read('{"finish":"original"}'), Finish.original);
    for (final f in Finish.values) {
      expect(read(Preferences(finish: f).encode()), f);
    }
  });

  testWidgets('slide unlocks, a tap never does, one tap locks', (tester) async {
    await open(tester, settings: night);
    await demo(tester);
    expect(find.byType(UnlockSlider), findsNothing);
    final bar = tester.getRect(latch());
    expect(bar.bottom, 832 - 16 - 14);
    expect(d.data!.locked, isTrue);
    expect(label(tester), contains('Unlock motor'));

    await tester.tapAt(bar.center);
    await tester.tapAt(Offset(bar.left + 42, bar.center.dy));
    await tester.pumpAndSettle();
    expect(d.data!.locked, isTrue);

    // Sixty percent of the travel warms the scooter and springs back.
    final travel = bar.width - bar.height;
    final knob = Offset(bar.left + 42, bar.center.dy);
    final short = await tester.startGesture(knob);
    await short.moveBy(Offset(travel * .6, 0));
    await tester.pump(const Duration(milliseconds: 40));
    expect(stage(tester).ignition, greaterThan(.5));
    expect(stage(tester).power, 0);
    await short.up();
    await tester.pumpAndSettle();
    expect(d.data!.locked, isTrue);
    expect(stage(tester).ignition, 0);

    // A drag that starts away from the lens does nothing.
    await tester.dragFrom(
      Offset(bar.left + 150, bar.center.dy),
      Offset(travel, 0),
    );
    await tester.pumpAndSettle();
    expect(d.data!.locked, isTrue);

    await tester.dragFrom(knob, Offset(travel * .9, 0));
    await tester.pumpAndSettle();
    expect(d.data!.locked, isFalse);
    expect(stage(tester).power, 1);
    expect(find.text('Unlocked'), findsOneWidget);
    expect(label(tester), contains('Lock motor'));

    await tester.tapAt(bar.center);
    await tester.pumpAndSettle();
    expect(d.data!.locked, isTrue);
    expect(stage(tester).power, 0);
    expect(stage(tester).ignition, 0);
  });

  testWidgets('every theme can be chosen and shows its own dashboard', (
    tester,
  ) async {
    await open(tester);
    await demo(tester);
    expect(find.byType(Stage), findsOneWidget);
    Future<void> choose(String name, Finish finish) async {
      await tester.tap(find.byTooltip('Settings'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text(name));
      await tester.pumpAndSettle();
      await tester.tap(find.text(name));
      await tester.pumpAndSettle();
      expect(d.preferences.finish, finish);
      expect(tester.takeException(), isNull);
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.byType(Stage), finish.v2 ? findsOneWidget : findsNothing);
      expect(
        find.byType(UnlockSlider),
        finish.v2 ? findsNothing : findsOneWidget,
      );
    }

    await choose('Day', Finish.day2);
    await choose('Glass', Finish.light);
    await choose('Dark glass', Finish.dark);
    await choose('Glass v2', Finish.night2);
    await choose('Original', Finish.original);
    await choose('Glass v2', Finish.night2);
  });

  testWidgets('unknown, connecting, failed and low battery', (tester) async {
    await open(tester, settings: night);
    d
      ..device = 'saved'
      ..data = null
      ..error = 'No response. Close Xiaomi Home, stay nearby and retry.';
    d.notifyListeners();
    await tester.pumpAndSettle();
    expect(find.text('Unknown'), findsOneWidget);
    expect(find.text('Reconnect'), findsOneWidget);
    expect(find.textContaining('No response'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await shoot(tester, 'v2-night-unknown');

    d
      ..error = null
      ..readingStatus = true
      ..progress = 'Looking for your scooter…';
    d.notifyListeners();
    for (var i = 0; i < 9; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(find.text('Connecting'), findsOneWidget);
    expect(find.textContaining('%'), findsNothing);
    await shoot(tester, 'v2-night-connecting');

    d
      ..readingStatus = false
      ..progress = null
      ..verified = true
      ..updated = DateTime(2026, 12, 23, 14, 41)
      ..data = (locked: true, battery: 12, range: 5.2, total: 12624.1);
    d.notifyListeners();
    await tester.pumpAndSettle();
    expect(find.text('Locked'), findsOneWidget);
    expect(find.text('12%'), findsOneWidget);
    await shoot(tester, 'v2-night-low');

    // A motor request keeps the old title until the scooter confirms.
    d.progress = 'Unlocking motor…';
    d.notifyListeners();
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 60));
    }
    expect(find.text('Locked'), findsOneWidget);
    expect(stage(tester).power, 0);
    d.progress = null;
    d.device = null;
    d.data = null;
    d.notifyListeners();
    await tester.pumpAndSettle();
  });

  testWidgets('real session: connect, unlock, lock and a failed reconnect', (
    tester,
  ) async {
    final radio = FakeRadio();
    radio.peripheral
      ..locked = true
      ..charging = false;
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(384, 832);
    addTearDown(tester.view.reset);
    final vault = MemoryVault()
      ..settings = night
      ..saved = Profile('local-test-1234', fixtureOwner);
    d = Dashboard(vault: vault, radio: radio);
    await tester.pumpWidget(RepaintBoundary(key: frame, child: ScooterApp(d)));
    await tester.pumpAndSettle();
    expect(d.error, isNull);
    expect(find.text('Locked'), findsOneWidget);
    expect(radio.peripheral.writes, 0);

    // The lens arrives first. Wheels and headlamp wait for the readback.
    final bar = tester.getRect(latch());
    radio.peripheral.dropFirstReadReply = true;
    await tester.dragFrom(
      Offset(bar.left + 42, bar.center.dy),
      Offset(bar.width - bar.height, 0),
    );
    await tester.pump(const Duration(milliseconds: 60));
    expect(d.busy, isTrue);
    expect(find.text('Locked'), findsOneWidget);
    expect(stage(tester).power, 0);
    // Further touches are ignored while a request is running.
    await tester.tapAt(bar.center);
    await tester.pumpAndSettle();
    expect(d.data?.locked, isFalse);
    expect(radio.peripheral.writes, 1);
    expect(stage(tester).power, 1);

    await tester.tapAt(bar.center);
    await tester.pumpAndSettle();
    expect(d.data?.locked, isTrue);
    expect(radio.peripheral.writes, 2);

    radio.peripheral
      ..closed = false
      ..pub.clear()
      ..reject = true;
    await tester.tap(find.byTooltip('Reconnect'));
    await tester.pumpAndSettle();
    expect(d.error, isNotNull);
    expect(find.text('Unknown'), findsOneWidget);
    expect(find.text('Reconnect'), findsOneWidget);
    radio.peripheral
      ..reject = false
      ..closed = false
      ..pub.clear();
    await tester.tapAt(bar.center);
    await tester.pumpAndSettle();
    expect(d.error, isNull);
    expect(find.text('Locked'), findsOneWidget);
    expect(radio.peripheral.writes, 2);
    await d.release();
  });

  testWidgets(
    'one haptic per tap and the same motor sounds as before',
    variant: TargetPlatformVariant.only(TargetPlatform.android),
    (tester) async {
      final messenger = tester.binding.defaultBinaryMessenger;
      const feedback = MethodChannel('scooter/feedback');
      final sounds = <String>[], calls = <String>[];
      var pulses = 0;
      messenger.setMockMethodCallHandler(feedback, (call) async {
        calls.add(call.method);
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
      await open(tester, settings: night);
      await demo(tester);
      final bar = tester.getRect(latch());
      sounds.clear();
      final slide = await tester.startGesture(
        Offset(bar.left + 42, bar.center.dy),
      );
      for (var i = 0; i < 6; i++) {
        await slide.moveBy(Offset((bar.width - bar.height) / 6, 0));
        await tester.pump(const Duration(milliseconds: 40));
      }
      await slide.up();
      await tester.pumpAndSettle();
      expect(sounds, containsAllInOrder(['touch', 'tick', 'snap', 'unlock']));
      expect(calls, contains('confirmUnlock'));
      sounds.clear();
      pulses = 0;
      await tester.tapAt(bar.center);
      await tester.pumpAndSettle();
      expect(sounds, ['stage', 'lock']);
      expect(pulses, 1);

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
      expect(d.preferences.divider, 2.1);
      await tap(find.text('Day'));
      await tap(find.text('Light on Lock'));
      await tap(find.text('Light on Unlock'));
      expect(find.text('Glass controls'), findsNothing);
      expect(d.preferences.finish, Finish.day2);
      expect(d.preferences.lockLight, isFalse);
      expect(d.preferences.unlockLight, isFalse);
      expect(d.preferences.glass, isTrue);
      expect(d.preferences.motorSound, MotorSound.metal);
    },
  );

  testWidgets('setup screens use the v2 material', (tester) async {
    await open(tester, settings: night);
    await tester.tap(find.text('Sign in with Xiaomi'));
    await tester.pumpAndSettle();
    await shoot(tester, 'v2-night-signin');
    await tester.pageBack();
    await tester.pumpAndSettle();
    await tester.tap(find.text('Advanced setup'));
    await tester.pumpAndSettle();
    await shoot(tester, 'v2-night-setup');
    expect(tester.takeException(), isNull);
  });

  for (final (name, size, scale) in [
    ('compact', const Size(320, 568), 1.0),
    ('landscape', const Size(780, 390), 1.0),
    ('large type', const Size(384, 832), 2.0),
    ('tablet', const Size(820, 1180), 1.0),
  ]) {
    testWidgets('Glass v2 fits $name', (tester) async {
      await open(tester, settings: night, size: size, scale: scale);
      expect(tester.takeException(), isNull);
      await shoot(tester, 'v2-fit-$name-welcome');
      await demo(tester);
      expect(tester.takeException(), isNull);
      await shoot(tester, 'v2-fit-$name');
      await tester.tap(find.byTooltip('Settings'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await shoot(tester, 'v2-fit-$name-settings');
    });
  }
}
