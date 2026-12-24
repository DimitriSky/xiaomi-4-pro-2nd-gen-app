import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:scooter_key/appearance.dart';
import 'package:scooter_key/controls/latch.dart';
import 'package:scooter_key/charging.dart';
import 'package:scooter_key/clay/material.dart';
import 'package:scooter_key/clay/panel.dart';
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
      '{"finish":"clay","look":3,"wideLatch":$wide,'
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

  double tone(WidgetTester tester) =>
      tester.widget<ClayTone>(find.byType(ClayTone)).warm;

  testWidgets('Clay displays checked state, corrected range and odometer', (
    tester,
  ) async {
    await open(tester);
    await shoot(tester, 'clay-welcome');
    d
      ..device = 'saved'
      ..verified = true
      ..updated = DateTime(2026, 12, 23, 6, 41)
      ..data = (locked: true, battery: 84, range: 38.2, total: 624.1);
    d.notifyListeners();
    await tester.pumpAndSettle();
    expect(find.text('Locked'), findsOneWidget);
    expect(find.text('84%'), findsOneWidget);
    expect(
      find.bySemanticsLabel(RegExp('Range 19.1 km, Odometer 624.1 km')),
      findsOneWidget,
    );
    await shoot(tester, 'clay-locked');
    d.progress = 'Unlocking motor…';
    d.notifyListeners();
    await tester.pump(const Duration(milliseconds: 550));
    expect(tone(tester), 0);
    expect(find.text('Locked'), findsOneWidget);
    d
      ..progress = null
      ..data = (locked: false, battery: 84, range: 38.2, total: 624.1);
    d.notifyListeners();
    await tester.pumpAndSettle();
    expect(tone(tester), 1);
    expect(find.text('Unlocked'), findsOneWidget);
    await shoot(tester, 'clay-unlocked');
    await tester.tap(find.byTooltip('Settings'));
    await tester.pumpAndSettle();
    await shoot(tester, 'clay-settings');
    expect(find.text('Light on Lock'), findsNothing);
    await tester.ensureVisible(find.text('Instrument'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Instrument'));
    await settleTheme(tester, d, Finish.instrument);
    await tester.ensureVisible(find.text('Clay'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Clay'));
    await settleTheme(tester, d, Finish.clay);
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.byType(ClayPanel), findsOneWidget);
    expect(tone(tester), 1);
    expect(tester.takeException(), isNull);
  });

  for (final (wide, fill) in [(false, false), (true, false), (false, true)]) {
    testWidgets('Clay demo slide and tap, wide $wide and fill $fill', (
      tester,
    ) async {
      await open(
        tester,
        settings: saved(wide: wide, fill: fill),
      );
      await demo(tester);
      final bar = tester.getRect(find.byType(Latch));
      final start = Offset(bar.left + 42, bar.center.dy);
      await tester.tapAt(start);
      await tester.pumpAndSettle();
      expect(d.data!.locked, isTrue);
      final finger = await tester.startGesture(start);
      await finger.moveBy(Offset(bar.width * .22, bar.height * .7));
      await tester.pump(const Duration(milliseconds: 220));
      expect(tone(tester), 0);
      await finger.moveBy(Offset(bar.width * .56, 0));
      await finger.up();
      await tester.pumpAndSettle();
      expect(d.data!.locked, isFalse);
      expect(tone(tester), 1);
      await shoot(tester, 'clay-demo-$wide-$fill');
      await tester.tapAt(bar.center);
      await tester.pumpAndSettle();
      if (fill) {
        expect(d.data!.locked, isTrue);
      } else {
        expect(d.data!.locked, isFalse);
        await tester.dragFrom(
          Offset(bar.right - 42, bar.center.dy),
          Offset(-bar.width * .78, 0),
        );
        await tester.pumpAndSettle();
        expect(d.data!.locked, isTrue);
      }
      expect(tone(tester), 0);
      expect(tester.takeException(), isNull);
    });
  }

  for (final (name, size, scale) in [
    ('compact', const Size(320, 568), 1.0),
    ('reference', const Size(384, 644), 1.0),
    ('large', const Size(360, 740), 2.0),
    ('landscape', const Size(832, 384), 1.0),
    ('tablet', const Size(820, 1180), 1.0),
  ]) {
    testWidgets('Clay fits $name even when charging or disconnected', (
      tester,
    ) async {
      await open(
        tester,
        size: size,
        scale: scale,
        settings: saved(battery: name != 'reference'),
      );
      d.device = 'saved';
      d.notifyListeners();
      await tester.pumpAndSettle();
      expect(find.text('Reconnect'), findsOneWidget);
      expect(find.text('Unknown'), findsOneWidget);
      await shoot(tester, 'clay-$name-unknown');
      d
        ..updated = DateTime(2026, 12, 23, 6, 41)
        ..data = (locked: true, battery: 100, range: 205.8, total: 12624.1)
        ..stats = const ChargeStats(charging: true);
      d.notifyListeners();
      await tester.pumpAndSettle();
      final scooter = find.byWidgetPredicate(
        (widget) => widget is CustomPaint && widget.painter is ClayScooter,
      );
      final timestamp = find.textContaining('Checked');
      if (name == 'landscape') {
        expect(
          tester.getTopRight(scooter).dx,
          lessThan(tester.getTopLeft(timestamp).dx),
        );
        final latchTop = tester.getTopLeft(find.byType(Latch)).dy;
        expect(tester.getBottomLeft(scooter).dy, lessThan(latchTop));
        expect(tester.getBottomLeft(find.text('100%')).dy, lessThan(latchTop));
      } else {
        expect(
          tester.getTopLeft(scooter).dy,
          greaterThan(tester.getBottomLeft(timestamp).dy),
        );
      }
      if (name == 'large' || name == 'compact') {
        final alert = find.textContaining('Keep the app open');
        expect(
          tester.getBottomLeft(alert).dy,
          lessThan(tester.getTopLeft(find.byType(Latch)).dy),
        );
      }
      await shoot(tester, 'clay-$name');
      expect(tester.takeException(), isNull);
    });
  }
}
