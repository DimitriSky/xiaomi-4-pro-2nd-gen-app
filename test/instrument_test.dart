import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:scooter_key/appearance.dart';
import 'package:scooter_key/controls/latch.dart';
import 'package:scooter_key/instrument/panel.dart';
import 'package:scooter_key/main.dart';
import 'package:scooter_key/scooter.dart';

import 'glass2_test.dart' show loadFonts;
import 'session_test.dart' show MemoryVault;
import 'theme_helpers.dart';

/// Set SCOOTER_PREVIEW to a folder to write the pictures used in the docs.
final preview = Platform.environment['SCOOTER_PREVIEW'];

void main() {
  setUpAll(loadFonts);

  late Dashboard d;
  final frame = GlobalKey();
  String saved({bool wide = false, bool fill = false, bool battery = false}) =>
      '{"finish":"instrument","look":3,"wideLatch":$wide,'
      '"fillUnlocked":$fill,"showBattery":$battery}';

  Future<void> open(
    WidgetTester tester, {
    String? settings,
    Size size = const Size(384, 832),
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
    d = Dashboard(vault: MemoryVault()..settings = settings ?? saved());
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
              .toImage(pixelRatio: 2.8125);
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

  for (final (name, wide, fill) in [
    ('round', false, false),
    ('wide', true, false),
    ('fill', false, true),
  ]) {
    testWidgets('Instrument, $name knob: slide unlocks, a tap locks', (
      tester,
    ) async {
      await open(
        tester,
        settings: saved(wide: wide, fill: fill),
      );
      if (name == 'round') await shoot(tester, 'steel-welcome');
      await demo(tester);
      expect(d.preferences.finish, Finish.instrument);
      await shoot(tester, 'steel-$name-locked');
      final bar = tester.getRect(find.byType(Latch));
      final travel = wide ? (bar.width - 12) / 2 : bar.width - bar.height;
      final thumb = await tester.startGesture(
        Offset(bar.left + 42, bar.center.dy),
      );
      for (var i = 0; i < 8; i++) {
        await thumb.moveBy(Offset(travel * .55 / 8, 0));
        await tester.pump(const Duration(milliseconds: 24));
      }
      await shoot(tester, 'steel-$name-slide');
      await thumb.moveBy(Offset(travel * .4, 0));
      await tester.pump(const Duration(milliseconds: 30));
      await thumb.up();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 220));
      await shoot(tester, 'steel-$name-confirm');
      await tester.pumpAndSettle();
      expect(d.data!.locked, isFalse);
      await shoot(tester, 'steel-$name-unlocked');
      if (fill) {
        await tester.tapAt(bar.center);
      } else {
        await tester.tapAt(bar.center);
        await tester.pumpAndSettle();
        expect(d.data!.locked, isFalse);
        await tester.dragFrom(
          Offset(bar.right - 42, bar.center.dy),
          Offset(-travel * .95, 0),
        );
      }
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 150));
      await shoot(tester, 'steel-$name-locking');
      await tester.pumpAndSettle();
      expect(d.data!.locked, isTrue);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('pictures of Instrument settings', (tester) async {
    await open(tester);
    await demo(tester);
    await tester.tap(find.byTooltip('Settings'));
    await tester.pumpAndSettle();
    await shoot(tester, 'steel-settings');
    expect(find.text('Light on Lock'), findsNothing);
    for (var i = 1; i < 4; i++) {
      await tester.drag(find.byType(ListView), const Offset(0, -560));
      await tester.pumpAndSettle();
      await shoot(tester, 'steel-settings-$i');
    }
    expect(tester.takeException(), isNull);
  });

  testWidgets('Instrument: unknown, connecting, failed and low battery', (
    tester,
  ) async {
    await open(tester, settings: saved(battery: true));
    d
      ..device = 'saved'
      ..data = null
      ..error = 'No response. Close Xiaomi Home, stay nearby and retry.';
    d.notifyListeners();
    await tester.pumpAndSettle();
    expect(find.text('Unknown'), findsOneWidget);
    expect(find.text('Reconnect'), findsOneWidget);
    expect(find.textContaining('No response'), findsOneWidget);
    await shoot(tester, 'steel-unknown');

    d
      ..error = null
      ..readingStatus = true
      ..progress = 'Looking for your scooter…';
    d.notifyListeners();
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(find.text('Connecting'), findsOneWidget);
    await shoot(tester, 'steel-connecting');

    d
      ..readingStatus = false
      ..progress = null
      ..verified = true
      ..updated = DateTime(2026, 12, 23, 14, 41)
      ..data = (locked: true, battery: 9, range: 5.2, total: 12624.1);
    d.notifyListeners();
    await tester.pumpAndSettle();
    expect(find.text('Locked'), findsOneWidget);
    await shoot(tester, 'steel-low');

    // The lamp blinks while the motor is asked, and stops with the answer.
    d.progress = 'Unlocking motor…';
    d.notifyListeners();
    await tester.pump(const Duration(milliseconds: 60));
    expect(find.text('Locked'), findsOneWidget);
    expect(tester.widget<PilotLamp>(find.byType(PilotLamp)).waiting, isTrue);
    d.progress = null;
    d.notifyListeners();
    await tester.pumpAndSettle();
    expect(tester.widget<PilotLamp>(find.byType(PilotLamp)).waiting, isFalse);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Instrument is chosen in Settings and left again', (
    tester,
  ) async {
    await open(tester, settings: '{"finish":"night2"}');
    await demo(tester);
    for (final (name, finish) in [
      ('Instrument', Finish.instrument),
      ('Glass v2', Finish.night2),
      ('Instrument', Finish.instrument),
      ('Original', Finish.original),
      ('Instrument', Finish.instrument),
    ]) {
      await tester.tap(find.byTooltip('Settings'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text(name));
      await tester.pumpAndSettle();
      await tester.tap(find.text(name));
      await settleTheme(tester, d, finish);
      expect(d.preferences.finish, finish);
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(
        find.byType(InstrumentPanel),
        finish == Finish.instrument ? findsOneWidget : findsNothing,
      );
      expect(tester.takeException(), isNull);
    }
  });

  testWidgets('setup screens use the steel material', (tester) async {
    await open(tester);
    await tester.tap(find.text('Sign in with Xiaomi'));
    await tester.pumpAndSettle();
    await shoot(tester, 'steel-signin');
    await tester.pageBack();
    await tester.pumpAndSettle();
    await tester.tap(find.text('Advanced setup'));
    await tester.pumpAndSettle();
    await shoot(tester, 'steel-setup');
    expect(tester.takeException(), isNull);
  });

  for (final (name, size, scale) in [
    ('small', const Size(320, 568), 1.0),
    ('large type', const Size(360, 740), 2.0),
    ('landscape', const Size(832, 384), 1.0),
    ('tablet', const Size(820, 1180), 1.0),
  ]) {
    testWidgets('Instrument fits: $name', (tester) async {
      await open(
        tester,
        settings: saved(battery: true),
        size: size,
        scale: scale,
      );
      await shoot(tester, 'steel-fit-$name-welcome');
      await demo(tester);
      await shoot(tester, 'steel-fit-$name');
      await tester.tap(find.byTooltip('Settings'));
      await tester.pumpAndSettle();
      await shoot(tester, 'steel-fit-$name-settings');
      expect(tester.takeException(), isNull);
    });
  }

  test('the range scale ends just above a full charge', () {
    expect(fullScale(null, null), 30);
    expect(fullScale(19.1, 84), 30);
    expect(fullScale(38.2, 84), 60);
    expect(fullScale(10, 100), 15);
    expect(fullScale(2, 0), 15);
    expect(fullScale(130, 100), 180);
  });
}
