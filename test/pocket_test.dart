import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:scooter_key/appearance.dart';
import 'package:scooter_key/controls/latch.dart';
import 'package:scooter_key/charging.dart';
import 'package:scooter_key/pocket/controls.dart';
import 'package:scooter_key/pocket/sprite.dart';
import 'package:scooter_key/pocket/panel.dart';
import 'package:scooter_key/main.dart';
import 'package:scooter_key/scooter.dart';

import 'glass2_test.dart' show loadFonts;
import 'session_test.dart' show MemoryVault;
import 'theme_helpers.dart';

/// Set SCOOTER_PREVIEW to a folder to write the pictures used in the docs.
final preview = Platform.environment['SCOOTER_PREVIEW'];

void main() {
  setUpAll(loadFonts);

  test(
    'Pocket has a one-bit mask, level axles and a continuous fork',
    () async {
      final parts = await PocketParts.load();
      addTearDown(parts.dispose);
      final image = parts.images['scooter']!;
      final data = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
      int alpha(int x, int y) => data!.getUint8((y * image.width + x) * 4 + 3);
      final shades = {
        for (var y = 0; y < image.height; y++)
          for (var x = 0; x < image.width; x++) alpha(x, y),
      };
      expect(shades, {0, 255});
      // Matching grip ends, with no lever hanging below or past the bar.
      for (var y = 3; y <= 16; y++) {
        for (var x = 146; x <= 162; x++) {
          expect(alpha(x, y), y <= 11 ? alpha(274 - x, y) : 0);
        }
        for (var x = 163; x < image.width; x++) {
          expect(alpha(x, y), 0);
        }
      }
      for (final center in [27, 175]) {
        expect(alpha(center, 168), 255);
        expect(alpha(center - 1, 168), 0);
        expect(alpha(center, 190), 255);
        // The top of each tyre stays clear of its guard.
        for (var dx = 0; dx <= 12; dx++) {
          final x = center + (center == 27 ? -dx : dx);
          final tyre = 168 - math.sqrt(22.5 * 22.5 - dx * dx).floor();
          final arch = 168 - math.sqrt(25 * 25 - dx * dx).ceil();
          expect(alpha(x, tyre), 255);
          expect(alpha(x, arch), 255);
          for (var y = arch + 1; y < tyre; y++) {
            expect(alpha(x, y), 0, reason: 'Obstructed tyre at ($x, $y)');
          }
        }
      }
      int leftEdge(int y) =>
          [for (int x = 130; x < 168; x++) x]
              .firstWhere((x) => alpha(x, y) == 255);
      for (var y = 130; y < 149; y++) {
        expect(
          leftEdge(y) - leftEdge(y + 1),
          inInclusiveRange(0, 1),
          reason: 'Kink at row $y',
        );
      }
    },
  );

  late Dashboard d;
  final frame = GlobalKey();
  String saved({bool wide = false, bool fill = false, bool battery = false}) =>
      '{"finish":"pocket","look":3,"wideLatch":$wide,'
      '"fillUnlocked":$fill,"showBattery":$battery}';

  Future<void> open(
    WidgetTester tester, {
    String? settings,
    Size size = const Size(384, 832),
    double scale = 1,
  }) async {
    const ratio = 2.0;
    tester.view.devicePixelRatio = ratio;
    tester.view.physicalSize = size * ratio;
    tester.view.viewPadding = size.height > 700
        ? const FakeViewPadding(top: 68, bottom: 32)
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
              .toImage(pixelRatio: 852 / 384);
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

  testWidgets('Pocket keeps measured values and state through a theme change', (
    tester,
  ) async {
    await open(
      tester,
      settings: const Preferences(
        finish: Finish.pocket,
        alerts: false,
      ).encode(),
    );
    await shoot(tester, 'pocket-welcome');
    d
      ..device = 'saved'
      ..verified = true
      ..stats = const ChargeStats(charging: true)
      ..data = (locked: true, battery: 84, range: 38.2, total: 624.1);
    d.notifyListeners();
    await tester.pumpAndSettle();
    expect(find.text('Locked'), findsOneWidget);
    expect(
      find.bySemanticsLabel(
        RegExp('Battery 84%, Charging, Range 19.1 km, Odometer 624.1 km'),
      ),
      findsOneWidget,
    );
    await shoot(tester, 'pocket-locked');
    d.progress = 'Unlocking motor…';
    d.notifyListeners();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('Locked'), findsOneWidget);
    d
      ..progress = null
      ..stats = const ChargeStats(charging: false)
      ..data = (locked: false, battery: 84, range: 38.2, total: 624.1);
    d.notifyListeners();
    await tester.pumpAndSettle();
    expect(find.text('Unlocked'), findsOneWidget);
    await shoot(tester, 'pocket-unlocked');
    await tester.tap(find.byTooltip('Settings'));
    await tester.pumpAndSettle();
    for (final f in [Finish.clay, Finish.pocket]) {
      final card = find.text(f.label);
      await tester.ensureVisible(card);
      await tester.pumpAndSettle();
      await tester.tap(card);
      await settleTheme(tester, d, f);
      expect(d.preferences.finish, f);
    }
    await shoot(tester, 'pocket-settings');
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.byType(PocketPanel), findsOneWidget);
    expect(find.text('Unlocked'), findsOneWidget);
  });

  testWidgets('Pocket setup and live measurements fit on a phone', (
    tester,
  ) async {
    await open(tester, settings: saved(wide: true));
    await tester.tap(find.text('Advanced setup'));
    await tester.pumpAndSettle();
    await shoot(tester, 'pocket-key');
    await tester.pageBack();
    await tester.pumpAndSettle();
    d
      ..device = 'saved'
      ..verified = true
      ..data = (locked: true, battery: 65, range: 54.6, total: 1234.5);
    d.notifyListeners();
    await tester.pumpAndSettle();
    await shoot(tester, 'pocket-wide');
    expect(
      find.bySemanticsLabel(RegExp('Battery 65%, Range 27.3 km')),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });

  // Measure the actual painted band between the light rim and the grip.
  // The two bar heights have different rim thicknesses.
  Future<void> checkClearance(
    WidgetTester tester, {
    required bool right,
  }) async {
    final paint = find.byWidgetPredicate(
      (w) => w is CustomPaint && w.painter is PocketTrack,
    );
    final track = tester.widget<CustomPaint>(paint).painter! as PocketTrack;
    final size = tester.getSize(paint);
    await tester.runAsync(() async {
      const scale = 4.0;
      final width = (size.width * scale).round();
      final height = (size.height * scale).round();
      final recorder = ui.PictureRecorder();
      track.paint(Canvas(recorder)..scale(scale), size);
      final picture = recorder.endRecording();
      final image = await picture.toImage(width, height);
      final bytes = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
      image.dispose();
      picture.dispose();
      bool dark(int x, int y) => bytes!.getUint8((y * width + x) * 4) < 128;
      void check(bool Function(int) at) {
        final samples = Iterable<int>.generate(height ~/ 3);
        final band = samples
            .skipWhile(at)
            .skipWhile((i) => !at(i))
            .takeWhile(at);
        expect(band.length / scale, closeTo(2.35, 1 / scale));
      }

      final x = (track.x * scale).round();
      check((i) => dark(x, i));
      check((i) => dark(x, height - 1 - i));
      check((i) => dark(right ? width - 1 - i : i, height ~/ 2));
    });
  }

  for (final (wide, fill) in [
    (false, false),
    (true, false),
    (false, true),
    (true, true),
  ]) {
    testWidgets('Pocket slide and tap, wide $wide, fill $fill', (tester) async {
      await open(
        tester,
        settings: saved(wide: wide, fill: fill),
      );
      await demo(tester);
      await checkClearance(tester, right: false);
      final latch = find.byType(Latch);
      final bar = tester.getRect(latch);
      final start = Offset(bar.left + 42, bar.center.dy);
      await tester.tapAt(start);
      await tester.pumpAndSettle();
      expect(d.data!.locked, isTrue);
      final finger = await tester.startGesture(start);
      await finger.moveBy(Offset(bar.width * .22, bar.height * .7));
      await tester.pump(const Duration(milliseconds: 200));
      await shoot(tester, 'pocket-drag-$wide-$fill');
      await finger.moveBy(Offset(bar.width * .56, 0));
      await finger.up();
      await tester.pumpAndSettle();
      expect(d.data!.locked, isFalse);
      await checkClearance(tester, right: true);
      await shoot(tester, 'pocket-demo-$wide-$fill');
      await tester.tap(latch);
      await tester.pumpAndSettle();
      if (fill) {
        expect(d.data!.locked, isTrue);
      } else {
        expect(d.data!.locked, isFalse);
        final lockStart = Offset(bar.right - 42, bar.center.dy);
        await tester.dragFrom(lockStart, Offset(-bar.width * .78, 0));
        await tester.pumpAndSettle();
        expect(d.data!.locked, isTrue);
      }
      expect(tester.takeException(), isNull);
    });
  }

  for (final (name, size, scale) in [
    ('small', const Size(320, 568), 1.0),
    ('large', const Size(360, 740), 2.0),
    ('landscape', const Size(832, 384), 1.0),
    ('tablet', const Size(820, 1180), 1.0),
  ]) {
    testWidgets('Pocket fits $name with optional metrics and long readings', (
      tester,
    ) async {
      await open(
        tester,
        size: size,
        scale: scale,
        settings: saved(battery: true, wide: true),
      );
      d.device = 'saved';
      d.notifyListeners();
      await tester.pumpAndSettle();
      expect(find.text('Reconnect'), findsOneWidget);
      expect(find.text('Unknown'), findsOneWidget);
      await shoot(tester, 'pocket-$name-unknown');
      d
        ..data = (locked: false, battery: 100, range: 246.8, total: 12624.1)
        ..stats = const ChargeStats(charging: true);
      d.notifyListeners();
      await tester.pumpAndSettle();
      final sprite = find.byWidgetPredicate(
        (w) => w is CustomPaint && w.painter is PocketScooter,
      );
      final status = tester.getRect(find.text('Unlocked'));
      final picture = tester.getRect(sprite);
      expect(picture.overlaps(status), isFalse);
      expect(
        picture.bottom,
        lessThan(tester.getTopLeft(find.byType(Latch)).dy),
      );
      final alert = tester.getRect(
        find.text('Keep the app open for the 90% alert'),
      );
      expect(alert.left, greaterThanOrEqualTo(16));
      expect(alert.bottom, lessThan(tester.getTopLeft(find.byType(Latch)).dy));
      await shoot(tester, 'pocket-$name');
      expect(tester.takeException(), isNull);
    });
  }
}
