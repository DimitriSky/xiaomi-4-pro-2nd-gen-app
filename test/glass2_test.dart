import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:scooter_key/appearance.dart';
import 'package:scooter_key/feedback.dart';
import 'package:scooter_key/controls/latch.dart';
import 'package:scooter_key/controls/mark.dart';
import 'package:scooter_key/controls/picker.dart';
import 'package:scooter_key/glass2/stage.dart';
import 'package:scooter_key/main.dart';
import 'package:scooter_key/scooter.dart';
import 'package:scooter_key/unlock_slider.dart';

import 'package:scooter_key/protocol.dart';
import 'package:scooter_key/xiaomi_auth.dart';

import 'session_test.dart' show FakeRadio, MemoryVault, fixtureOwner;
import 'ui_test.dart' show FakeXiaomiDriver;
import 'theme_helpers.dart';

/// Set SCOOTER_PREVIEW to a folder to write the pictures used in the docs.
final preview = Platform.environment['SCOOTER_PREVIEW'];

Future<void> loadFonts() async {
  final root = Platform.environment['FLUTTER_ROOT'];
  for (final (family, path) in [
    ('Pocket', 'assets/fonts/Pocket.ttf'),
    ('Fredoka', 'assets/fonts/Fredoka.ttf'),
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
  setUpAll(loadFonts);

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
    await prepareTheme(tester, d);
    await tester.pumpWidget(RepaintBoundary(key: frame, child: ScooterApp(d)));
    await tester.pumpAndSettle();
  }

  Future<void> shoot(WidgetTester tester, String name) async {
    if (preview == null) return;
    await settleThumbnails(tester);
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

  test('battery details start off and stay as chosen', () {
    bool read(String s) => Preferences.decode(s).showBattery;
    expect(const Preferences().showBattery, isFalse);
    expect(read('{}'), isFalse);
    expect(read('{"look":2,"showBattery":true}'), isFalse);
    for (final on in [true, false]) {
      expect(read(Preferences(showBattery: on).encode()), on);
    }
    // The theme saved by the previous version is not touched.
    expect(
      Preferences.decode('{"look":2,"finish":"dark"}').finish,
      Finish.dark,
    );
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
    expect(d.data!.locked, isFalse);

    await tester.dragFrom(
      Offset(bar.right - 42, bar.center.dy),
      Offset(-travel * .9, 0),
    );
    await tester.pumpAndSettle();
    expect(d.data!.locked, isTrue);
    expect(stage(tester).power, 0);
    expect(stage(tester).ignition, 0);
  });

  // The base of the thumb often brushes the bar while the thumb slides.
  for (final wide in [false, true]) {
    for (final palm in ['rests', 'lifts', 'is rejected', 'was there first']) {
      testWidgets('a second touch that $palm never stops the '
          '${wide ? 'wide' : 'round'} handle', (tester) async {
        await open(
          tester,
          settings: '{"finish":"night2","look":3,"wideLatch":$wide}',
        );
        await demo(tester);
        final bar = tester.getRect(latch());
        final grip = Offset(bar.left + 42, bar.center.dy);
        final spot = Offset(bar.right - 40, bar.bottom - 12);
        final travel = wide ? (bar.width - 12) / 2 : bar.width - bar.height;
        final before = palm == 'was there first'
            ? await tester.startGesture(spot, pointer: 8)
            : null;
        final thumb = await tester.startGesture(grip, pointer: 7);
        Future<void> slide(double share) async {
          for (var i = 0; i < 10; i++) {
            await thumb.moveBy(Offset(travel * share / 10, 0));
            await tester.pump(const Duration(milliseconds: 16));
          }
        }

        await slide(.4);
        final other = before ?? await tester.startGesture(spot, pointer: 8);
        await tester.pump(const Duration(milliseconds: 16));
        if (palm == 'lifts') await other.up();
        if (palm == 'is rejected') await other.cancel();
        await slide(.5);
        await tester.pump(const Duration(milliseconds: 200));
        expect(stage(tester).ignition, greaterThan(.8));
        await thumb.up();
        if (palm == 'rests' || before != null) await other.up();
        await tester.pumpAndSettle();
        expect(d.data!.locked, isFalse);
      });
    }
  }

  testWidgets('a cancelled slide never unlocks', (tester) async {
    await open(tester, settings: night);
    await demo(tester);
    final bar = tester.getRect(latch());
    final thumb = await tester.startGesture(
      Offset(bar.left + 42, bar.center.dy),
    );
    await thumb.moveBy(Offset((bar.width - bar.height) * .95, 0));
    await tester.pump(const Duration(milliseconds: 40));
    await thumb.cancel();
    await tester.pumpAndSettle();
    expect(d.data!.locked, isTrue);
    expect(stage(tester).ignition, 0);
  });

  testWidgets(
    'theme cards scroll from screen edges without selecting or shifting the page',
    (tester) async {
      await open(tester);
      await demo(tester);
      await tester.tap(find.byTooltip('Settings'));
      await tester.pumpAndSettle();

      final strip = find.byType(ThemeStrip);
      final viewport = tester.getRect(strip);
      final mode = find.byType(Choice<Finish>);
      final toggle = tester.getRect(mode);
      final first = find.text('Glass v2');
      final last = find.text('Original');
      final initial = tester.getCenter(first);
      final distance = tester.getCenter(last).dx - initial.dx;
      expect(viewport.left, 0);
      expect(viewport.right, tester.view.physicalSize.width);
      expect(toggle.left, 20);
      expect(toggle.right, viewport.right - 20);
      expect(tester.getRect(last).right, greaterThan(viewport.right));

      // Start in the margin that used to sit outside the picker.
      await tester.dragFrom(
        viewport.centerRight - const Offset(5, 0),
        Offset(-distance, 0),
      );
      await tester.pumpAndSettle();
      expect(tester.getRect(first).left, lessThan(20));
      expect(tester.getRect(last).right, lessThan(viewport.right - 20));
      expect(tester.getRect(mode), toggle);
      expect(d.preferences.finish, Finish.night2);
      await shoot(tester, 'appearance-end');

      await tester.dragFrom(
        viewport.centerLeft + const Offset(5, 0),
        Offset(distance, 0),
      );
      await tester.pumpAndSettle();
      expect(tester.getCenter(first), initial);
      expect(d.preferences.finish, Finish.night2);

      await tester.dragFrom(viewport.center, const Offset(0, -115));
      await tester.pumpAndSettle();
      expect(tester.getCenter(first).dx, initial.dx);
      expect(tester.getCenter(first).dy, lessThan(initial.dy));
      expect(d.preferences.finish, Finish.night2);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'the theme strip stays full width on a tablet while other settings stay centered',
    (tester) async {
      await open(tester, size: const Size(820, 1180));
      await tester.tap(find.byTooltip('Settings'));
      await tester.pumpAndSettle();
      final strip = tester.getRect(find.byType(ThemeStrip));
      final mode = tester.getRect(find.byType(Choice<Finish>));
      expect(strip.width, 820);
      expect(mode.width, 480);
      expect(mode.center.dx, strip.center.dx);
      expect(
        (tester.getCenter(find.text('Glass v2')).dx +
                tester.getCenter(find.text('Original')).dx) /
            2,
        closeTo(strip.center.dx, .01),
      );
    },
  );

  testWidgets('every theme can be chosen and shows its own dashboard', (
    tester,
  ) async {
    await open(tester);
    await demo(tester);
    expect(find.byType(Stage), findsOneWidget);
    Future<void> choose(String name, Finish finish) async {
      await tester.tap(find.byTooltip('Settings'));
      await tester.pumpAndSettle();
      final option = name == 'Day'
          ? find.bySemanticsLabel(name)
          : find.text(name);
      await tester.ensureVisible(option);
      await tester.pumpAndSettle();
      await tester.tap(option);
      await settleTheme(tester, d, finish);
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
    await prepareTheme(tester, d);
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

    await tester.dragFrom(
      Offset(bar.right - 42, bar.center.dy),
      Offset(-(bar.width - bar.height), 0),
    );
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
      await open(
        tester,
        settings: '{"finish":"night2","look":2,"fillUnlocked":true}',
      );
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
      await tap(find.bySemanticsLabel('Day'));
      await settleTheme(tester, d, Finish.day2);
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

  testWidgets('every settings control clicks, and sounds sit in two columns', (
    tester,
  ) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    final sounds = <String>[];
    final messenger = tester.binding.defaultBinaryMessenger;
    const feedback = MethodChannel('scooter/feedback');
    messenger.setMockMethodCallHandler(feedback, (call) async {
      if (call.method == 'sound') {
        sounds.add((call.arguments as Map)['kind'] as String);
      }
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(feedback, null));
    await open(tester, settings: night);
    await demo(tester);
    await tester.tap(find.byTooltip('Settings'));
    await tester.pumpAndSettle();
    Future<void> tap(Finder target, String sound) async {
      if (target.evaluate().isEmpty) {
        await tester.scrollUntilVisible(
          target,
          160,
          scrollable: find.byType(Scrollable).first,
        );
      }
      await tester.ensureVisible(target);
      await tester.pumpAndSettle();
      sounds.clear();
      await tester.tap(target);
      await tester.pumpAndSettle();
      expect(sounds, [sound], reason: target.toString());
    }

    await tap(find.byTooltip('Increase divider'), 'stage');
    await tap(find.byTooltip('Decrease divider'), 'stage');
    await tap(find.byTooltip('Increase divider'), 'stage');
    await tap(find.text('Reset'), 'stage');
    await tap(find.bySemanticsLabel('Day'), 'stage');
    await settleTheme(tester, d, Finish.day2);
    await tap(find.bySemanticsLabel('Night'), 'stage');
    await settleTheme(tester, d, Finish.night2);
    await tap(find.text('Light on Lock'), 'stage');
    await tap(find.bySemanticsLabel('Wide handle'), 'stage');
    await tap(find.text('Full-width Lock button'), 'stage');
    await shoot(tester, 'v2-night-options');
    await tap(find.bySemanticsLabel('Big front wheel'), 'stage');
    await tap(find.text('Animated letters'), 'stage');
    await tap(find.text('Glass chime'), 'chime_lock');
    await tap(find.text('Play unlock'), 'chime_unlock');
    await tap(find.text('Soft magnet'), 'magnet_lock');
    await tap(find.text('Play lock'), 'magnet_lock');
    await tap(find.text('90% charge alert'), 'stage');
    await tester.scrollUntilVisible(
      find.text('Motor sounds'),
      -200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.ensureVisible(find.text('Motor sounds'));
    await tester.pumpAndSettle();
    await shoot(tester, 'v2-night-sounds');
    final metal = tester.getRect(find.text('Metal latch'));
    final chime = tester.getRect(find.text('Glass chime'));
    final deep = tester.getRect(find.text('Deep clunk'));
    expect(
      MotorSound.columns.expand((c) => c).toSet(),
      MotorSound.values.toSet(),
    );
    for (final cue in MotorSound.values.expand((s) => [s.lock, s.unlock])) {
      expect(File('assets/sounds/${cue.wireName}.wav').existsSync(), isTrue);
    }
    expect(chime.top, metal.top);
    expect(chime.left, greaterThan(metal.right));
    expect(deep.left, metal.left);

    final saved = Preferences.decode(d.preferences.encode());
    expect(saved.wideLatch, isTrue);
    expect(saved.fillUnlocked, isTrue);
    expect(saved.frontWheelLogo, isTrue);
    expect(saved.logoMotion, isFalse);
    expect(saved.motorSound, MotorSound.magnet);
    const defaults = Preferences();
    expect(defaults.wideLatch || defaults.fillUnlocked, isFalse);
    expect(defaults.logoMotion, isTrue);
    debugDefaultTargetPlatformOverride = null;
  });

  for (final (name, wide, fill, height) in [
    ('wide', true, false, 96.0),
    ('fill', false, true, 84.0),
    ('wide-fill', true, true, 96.0),
  ]) {
    testWidgets('latch variant $name', (tester) async {
      await open(
        tester,
        settings:
            '{"finish":"night2","look":2,"wideLatch":$wide,"fillUnlocked":$fill,"frontWheelLogo":$wide}',
      );
      await demo(tester);
      final bar = tester.getRect(latch());
      expect(bar.height, height);
      expect(bar.bottom, 832 - 16 - 14);
      await shoot(tester, 'v2-$name-locked');
      final handle = wide ? (bar.width - 12) / 2 : height - 12;
      final travel = bar.width - 12 - handle;
      // The whole handle can be grabbed, not only its middle.
      final grip = Offset(bar.left + handle * .85, bar.center.dy);
      final short = await tester.startGesture(grip);
      await short.moveBy(Offset(travel * .5, 0));
      await tester.pump(const Duration(milliseconds: 60));
      await tester.pump(const Duration(milliseconds: 60));
      await shoot(tester, 'v2-$name-slide');
      await short.up();
      await tester.pumpAndSettle();
      expect(d.data!.locked, isTrue);
      await tester.tapAt(bar.center);
      await tester.pumpAndSettle();
      expect(d.data!.locked, isTrue);

      await tester.dragFrom(grip, Offset(travel * .8, 0));
      await tester.pumpAndSettle();
      expect(d.data!.locked, isFalse);
      expect(find.text('Lock motor'), fill ? findsOneWidget : findsNothing);
      await shoot(tester, 'v2-$name-unlocked');

      // Swiping the large button does nothing. One tap locks.
      // On the slider, a tap does nothing and dragging left locks.
      if (fill) {
        await tester.dragFrom(bar.center, Offset(-travel, 0));
        await tester.pumpAndSettle();
        expect(d.data!.locked, isFalse);
        await tester.tapAt(Offset(bar.left + 40, bar.center.dy));
      } else {
        await tester.tapAt(Offset(bar.left + 40, bar.center.dy));
        await tester.pumpAndSettle();
        expect(d.data!.locked, isFalse);
        await tester.dragFrom(
          Offset(bar.right - handle * .85, bar.center.dy),
          Offset(-travel * .8, 0),
        );
      }
      await tester.pump();
      for (var i = 0; i < 5; i++) {
        await tester.pump(const Duration(milliseconds: 24));
      }
      await shoot(tester, 'v2-$name-locking');
      await tester.pumpAndSettle();
      expect(d.data!.locked, isTrue);
      expect(find.text('Lock motor'), findsNothing);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('the sample latch never reaches the scooter', (tester) async {
    await open(tester, settings: night);
    await demo(tester);
    await tester.tap(find.byTooltip('Settings'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.textContaining('Try it here'),
      160,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.ensureVisible(latch());
    await tester.pumpAndSettle();
    final bar = tester.getRect(latch());
    await shoot(tester, 'v2-night-control');
    expect(label(tester), contains('Practice: Unlock motor'));
    await tester.dragFrom(
      Offset(bar.left + 42, bar.center.dy),
      Offset(bar.width, 0),
    );
    await tester.pumpAndSettle();
    expect(label(tester), contains('Practice: Lock motor'));
    expect(d.data!.locked, isTrue);
  });

  testWidgets('pictures of both logos', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(420, 260);
    addTearDown(tester.view.reset);
    Widget sheet() => RepaintBoundary(
      key: frame,
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        home: Material(
          child: Column(
            children: [
              for (final finish in [Finish.night2, Finish.day2])
                Expanded(
                  child: Appearance(
                    finish,
                    child: ColoredBox(
                      color: finish.base,
                      child: Row(
                        children: [
                          for (final front in [false, true])
                            Expanded(
                              child: Center(
                                child: KeyBrand(replay: 0, front: front),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
    await tester.pumpWidget(sheet());
    await tester.pump(const Duration(milliseconds: 620));
    await shoot(tester, 'v2-logos-moving');
    await tester.pumpAndSettle();
    await shoot(tester, 'v2-logos');
  });

  testWidgets('letters animate unless switched off', (tester) async {
    int letters() => find
        .descendant(of: find.byType(KeyBrand), matching: find.byType(Text))
        .evaluate()
        .length;
    for (final motion in [true, false]) {
      final dash = Dashboard(
        vault: MemoryVault()
          ..settings = '{"finish":"night2","look":2,"logoMotion":$motion}',
      );
      await prepareTheme(tester, dash);
      await dash.start();
      await tester.pumpWidget(ScooterApp(dash, key: ValueKey(motion)));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(letters(), motion ? greaterThan(5) : 1);
      await tester.pumpAndSettle();
      expect(letters(), 1);
    }
  });

  testWidgets('key settings for a saved scooter', (tester) async {
    final radio = FakeRadio();
    radio.peripheral.locked = true;
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(384, 832);
    tester.view.viewPadding = const FakeViewPadding(top: 34, bottom: 16);
    tester.view.padding = tester.view.viewPadding;
    addTearDown(tester.view.reset);
    final vault = MemoryVault()
      ..settings = night
      ..saved = Profile(
        'local-test-1234',
        fixtureOwner,
        mac: 'AA:BB:CC:00:11:22',
        name: 'Test scooter',
      );
    d = Dashboard(vault: vault, radio: radio);
    await prepareTheme(tester, d);
    await tester.pumpWidget(RepaintBoundary(key: frame, child: ScooterApp(d)));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Settings'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('Key settings'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Key settings'));
    await tester.pumpAndSettle();
    expect(find.text('Test scooter'), findsOneWidget);
    expect(find.text('••:••:••:00:11:22'), findsOneWidget);
    expect(find.byType(TextField), findsNothing);
    await shoot(tester, 'v2-night-key');

    Future<void> tap(Finder target) async {
      await tester.ensureVisible(target);
      await tester.pumpAndSettle();
      await tester.tap(target);
      await tester.pumpAndSettle();
    }

    // Typing a key by hand is two steps away, behind the Xiaomi sign-in.
    await tap(find.text('Replace key'));
    expect(find.text('Sign in with Xiaomi'), findsOneWidget);
    expect(find.textContaining('Import owner key'), findsNothing);
    await shoot(tester, 'v2-night-replace');
    await tap(find.text('Other ways'));
    expect(find.textContaining('Import owner key'), findsOneWidget);
    await tap(find.textContaining('manual BLE key'));
    expect(find.text('Enter key manually'), findsOneWidget);
    // With passcode comes first and is preselected.
    expect(
      tester.getRect(find.bySemanticsLabel('With passcode')).left,
      lessThan(tester.getRect(find.bySemanticsLabel('No passcode')).left),
    );
    expect(find.text('Scooter PIN'), findsOneWidget);
    await shoot(tester, 'v2-night-manual');
    await tap(find.bySemanticsLabel('No passcode'));
    expect(find.text('Scooter PIN'), findsNothing);
    await tester.enterText(find.byType(TextField).first, 'ab cd');
    await tester.pumpAndSettle();
    expect(find.text('4 of 64'), findsOneWidget);
    await tap(find.text('Verify & connect'));
    expect(find.textContaining('Check your 64-character'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.text('Key settings'), findsOneWidget);

    await tap(find.text('Forget scooter'));
    expect(find.text('Forget scooter?'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(vault.saved, isNotNull);
    expect(radio.peripheral.writes, 0);
    expect(tester.takeException(), isNull);
    await d.release();
  });

  testWidgets('Replace key signs in, asks for the PIN and saves a new key', (
    tester,
  ) async {
    final radio = _Reconnecting();
    radio.peripheral.locked = true;
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(384, 832);
    addTearDown(tester.view.reset);
    final vault = MemoryVault()
      ..settings = night
      ..saved = Profile('local-test-1234', fixtureOwner, name: 'Old name');
    d = Dashboard(vault: vault, radio: radio);
    final driver = FakeXiaomiDriver(
      result: [
        OwnedScooter(
          did: '7',
          name: 'New name',
          mac: 'AA:BB:CC:00:11:22',
          keyHex: fixtureOwner.encrypted,
          keyFormat: KeyFormat.pinEncrypted,
        ),
      ],
    );
    await prepareTheme(tester, d);
    await tester.pumpWidget(
      RepaintBoundary(
        key: frame,
        child: ScooterApp(d, authDriver: driver),
      ),
    );
    await tester.pumpAndSettle();
    Future<void> tap(Finder target) async {
      if (target.evaluate().isEmpty) {
        await tester.scrollUntilVisible(
          target,
          200,
          scrollable: find.byType(Scrollable).first,
        );
      }
      await tester.ensureVisible(target);
      await tester.pumpAndSettle();
      await tester.tap(target);
      await tester.pumpAndSettle();
    }

    await tap(find.byTooltip('Settings'));
    await tap(find.text('Key settings'));
    await tap(find.text('Replace key'));
    await tap(find.text('Sign in with Xiaomi'));
    expect(find.text('New name'), findsOneWidget);
    await tester.enterText(find.byType(TextField), fixtureOwner.pin);
    await tester.pumpAndSettle();
    await shoot(tester, 'v2-night-replace-pin');
    await tap(find.text('Verify & connect'));
    await tester.pump(const Duration(seconds: 2));
    await tester.pumpAndSettle();
    expect(d.error, isNull);
    expect(vault.saved!.name, 'New name');
    expect(find.text('Locked'), findsOneWidget);
    expect(radio.peripheral.writes, 0);
    await d.release();
  });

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
      await open(
        tester,
        settings: '{"finish":"night2","look":3,"showBattery":true}',
        size: size,
        scale: scale,
      );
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

/// A scooter that accepts a new session after the old one is closed.
class _Reconnecting extends FakeRadio {
  @override
  Future<Link> connect(String id) async => peripheral
    ..closed = false
    ..pub.clear();
}
