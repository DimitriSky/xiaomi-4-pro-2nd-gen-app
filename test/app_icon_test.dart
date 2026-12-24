import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:scooter_key/appearance.dart';
import 'package:scooter_key/controls/mark.dart';
import 'package:scooter_key/controls/picker.dart';
import 'package:scooter_key/main.dart';
import 'package:scooter_key/scooter.dart';

import 'glass2_test.dart' show loadFonts;
import 'session_test.dart' show MemoryVault;
import 'theme_helpers.dart';

final preview = Platform.environment['SCOOTER_PREVIEW'];
const _androidOnly = TargetPlatformVariant(<TargetPlatform>{
  TargetPlatform.android,
});

class _MockIconChannel {
  _MockIconChannel(WidgetTester tester, {this.osFront = false})
    : _messenger = tester.binding.defaultBinaryMessenger {
    _messenger.setMockMethodCallHandler(_channel, _handle);
  }

  static const _channel = MethodChannel('scooter/icon');
  final TestDefaultBinaryMessenger _messenger;
  bool osFront;
  int gets = 0;
  final List<bool> sets = [];
  PlatformException? nextError;
  Completer<void>? holdNextSet;

  Future<Object?> _handle(MethodCall call) async {
    switch (call.method) {
      case 'get':
        gets++;
        return osFront;
      case 'set':
        final requested = call.arguments as bool;
        sets.add(requested);
        final hold = holdNextSet;
        if (hold != null) {
          holdNextSet = null;
          await hold.future;
        }
        final err = nextError;
        if (err != null) {
          nextError = null;
          throw err;
        }
        osFront = requested;
        return osFront;
      default:
        return null;
    }
  }

  void dispose() {
    _messenger.setMockMethodCallHandler(_channel, null);
  }
}

void main() {
  setUpAll(loadFonts);

  test('both rear and front marks fit strictly inside Android 66/108 dp safe circle', () async {
    const density = 4.0;
    const layerPx = 432;
    const center = 216.0;
    const safeRadiusPx = 33.0 * density; // 132 px (66 dp diameter)

    for (final front in [false, true]) {
      final recorder = ui.PictureRecorder();
      final canvas = Canvas(recorder);
      const size = 432.0;
      const side = size * .42;
      final dx = front ? side * .018 : side * .005;
      const dy = side * .005;
      canvas.translate((size - side) / 2 + dx, (size - side) / 2 + dy);
      KeyLine(
        day: false,
        front: front,
        glow: false,
      ).paint(canvas, const Size.square(side));
      final picture = recorder.endRecording();
      final image = await picture.toImage(layerPx, layerPx);
      final rgba = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
      image.dispose();
      picture.dispose();

      var maxDistPx = 0.0;
      var pixelCount = 0;
      for (var y = 0; y < layerPx; y++) {
        for (var x = 0; x < layerPx; x++) {
          final alpha = rgba!.getUint8((y * layerPx + x) * 4 + 3);
          if (alpha > 0) {
            pixelCount++;
            final dist = math.sqrt(
              (x + .5 - center) * (x + .5 - center) +
                  (y + .5 - center) * (y + .5 - center),
            );
            if (dist > maxDistPx) maxDistPx = dist;
          }
        }
      }
      expect(pixelCount, greaterThan(500));
      expect(
        maxDistPx,
        lessThan(safeRadiusPx - 5 * density),
        reason: 'front=$front mark exceeded safe 66/108 dp radius',
      );
    }
  });

  Finder verticalSettingsScrollable() => find
      .descendant(
        of: find.byType(ListView),
        matching: find.byWidgetPredicate(
          (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
        ),
      )
      .first;

  Future<void> bringIntoView(
    WidgetTester tester,
    Finder target, {
    double step = 160,
    double alignment = 0.2,
  }) async {
    if (target.evaluate().isEmpty) {
      await tester.scrollUntilVisible(
        target,
        step,
        scrollable: verticalSettingsScrollable(),
      );
    }
    await tester.ensureVisible(target);
    await Scrollable.ensureVisible(
      tester.element(target),
      alignment: alignment,
    );
    await tester.pumpAndSettle();
  }

  Future<Dashboard> openSettings(
    WidgetTester tester, {
    required _MockIconChannel channel,
    Finish finish = Finish.night2,
    bool frontWheelLogo = false,
    Size size = const Size(384, 832),
    double textScale = 1.0,
    GlobalKey? frameKey,
  }) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = size;
    tester.view.viewPadding = size.height > 700
        ? const FakeViewPadding(top: 34, bottom: 16)
        : FakeViewPadding.zero;
    tester.view.padding = tester.view.viewPadding;
    tester.platformDispatcher.textScaleFactorTestValue = textScale;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    addTearDown(channel.dispose);

    final vault = MemoryVault()
      ..settings = Preferences(
        finish: finish,
        frontWheelLogo: frontWheelLogo,
      ).encode();
    final d = Dashboard(vault: vault);
    await prepareTheme(tester, d);
    final app = ScooterApp(d);
    await tester.pumpWidget(
      frameKey == null ? app : RepaintBoundary(key: frameKey, child: app),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Settings'));
    await tester.pumpAndSettle();
    return d;
  }

  testWidgets(
    'startup and resume never auto-switch OS icon even when frontWheelLogo is true',
    variant: _androidOnly,
    (tester) async {
      final channel = _MockIconChannel(tester, osFront: false);
      final d = await openSettings(
        tester,
        channel: channel,
        frontWheelLogo: true,
      );

      expect(d.preferences.frontWheelLogo, isTrue);
      expect(d.frontWheelIcon, isFalse);
      expect(channel.sets, isEmpty);

      d.background();
      d.resume();
      await tester.pumpAndSettle();
      expect(channel.sets, isEmpty);
      expect(d.frontWheelIcon, isFalse);

      await bringIntoView(tester, find.byType(AppIconPicker));
      final rearSem = tester.getSemantics(
        find.bySemanticsLabel('App icon: Big rear wheel'),
      );
      final frontSem = tester.getSemantics(
        find.bySemanticsLabel('App icon: Big front wheel'),
      );
      expect(rearSem.flagsCollection.isSelected, ui.Tristate.isTrue);
      expect(frontSem.flagsCollection.isSelected, ui.Tristate.isFalse);
    },
  );

  testWidgets(
    'card composition and order: Big rear wheel then Big front wheel right after Logo, absent in legacy themes',
    variant: _androidOnly,
    (tester) async {
      final channel = _MockIconChannel(tester, osFront: false);
      final d = await openSettings(
        tester,
        channel: channel,
        size: const Size(384, 1200),
      );
      await bringIntoView(tester, find.text('Logo'), alignment: 0.05);

      final logoHeading = tester.getRect(find.text('Logo'));
      final appIconHeading = tester.getRect(find.text('App icon'));
      final pickerRect = tester.getRect(find.byType(AppIconPicker));
      expect(appIconHeading.top, greaterThan(logoHeading.bottom));
      expect(pickerRect.top, greaterThan(appIconHeading.bottom));

      final rearCard = tester.getRect(
        find.bySemanticsLabel('App icon: Big rear wheel'),
      );
      final frontCard = tester.getRect(
        find.bySemanticsLabel('App icon: Big front wheel'),
      );
      expect(rearCard.left, lessThan(frontCard.left));
      expect(rearCard.top, frontCard.top);

      // Legacy themes do not include Logo or App icon.
      for (final legacy in [Finish.dark, Finish.light, Finish.original]) {
        await d.savePreferences(Preferences(finish: legacy));
        await settleTheme(tester, d, legacy);
        expect(find.text('App icon'), findsNothing);
        expect(find.byType(AppIconPicker), findsNothing);
      }
    },
  );

  testWidgets(
    'switching Logo updates App icon, while tapping App icon card leaves Logo unchanged',
    variant: _androidOnly,
    (tester) async {
      final channel = _MockIconChannel(tester, osFront: false);
      final d = await openSettings(
        tester,
        channel: channel,
        size: const Size(384, 1100),
      );

      await bringIntoView(tester, find.text('Logo'), alignment: 0.05);
      await tester.tap(
        find.bySemanticsLabel('Big front wheel'),
        warnIfMissed: false,
      );
      await tester.pumpAndSettle();

      expect(d.preferences.frontWheelLogo, isTrue);
      expect(d.frontWheelIcon, isTrue);
      expect(channel.osFront, isTrue);
      expect(channel.sets, [true]);

      // 2. Tapping App icon -> Big rear wheel changes ONLY OS icon; Logo stays front!
      await bringIntoView(tester, find.byType(AppIconPicker));
      await tester.tap(find.bySemanticsLabel('App icon: Big rear wheel'));
      await tester.pumpAndSettle();

      expect(d.frontWheelIcon, isFalse);
      expect(channel.osFront, isFalse);
      expect(channel.sets, [true, false]);
      expect(d.preferences.frontWheelLogo, isTrue);

      // 3. Tapping the already-active App icon card makes no redundant OS set call.
      await tester.tap(find.bySemanticsLabel('App icon: Big rear wheel'));
      await tester.pumpAndSettle();
      expect(channel.sets, [true, false]);
    },
  );

  testWidgets(
    'system error shows message, reverts card to real OS icon, and keeps Logo preference saved',
    variant: _androidOnly,
    (tester) async {
      final channel = _MockIconChannel(tester, osFront: false);
      final d = await openSettings(
        tester,
        channel: channel,
        size: const Size(384, 1100),
      );

      channel.nextError = PlatformException(
        code: 'icon_failed',
        message: 'Launcher rejected change',
      );
      await bringIntoView(tester, find.text('Logo'), alignment: 0.05);
      await tester.tap(
        find.bySemanticsLabel('Big front wheel'),
        warnIfMissed: false,
      );
      await tester.pumpAndSettle();

      expect(d.preferences.frontWheelLogo, isTrue);
      expect(d.frontWheelIcon, isFalse);
      expect(
        find.text('Could not change the app icon. Try again.'),
        findsOneWidget,
      );

      await bringIntoView(tester, find.byType(AppIconPicker));
      expect(
        tester
            .getSemantics(find.bySemanticsLabel('App icon: Big rear wheel'))
            .flagsCollection
            .isSelected,
        ui.Tristate.isTrue,
      );

      // Unsupported failure via direct card tap.
      ScaffoldMessenger.of(tester.element(find.byType(AppIconPicker)))
          .removeCurrentSnackBar();
      await tester.pumpAndSettle();
      channel.nextError = PlatformException(
        code: 'unsupported',
        message: 'Unsupported',
      );
      await bringIntoView(tester, find.byType(AppIconPicker), alignment: 0.35);
      await tester.tap(find.bySemanticsLabel('App icon: Big front wheel'));
      await tester.pumpAndSettle();

      expect(d.frontWheelIcon, isFalse);
      expect(
        find.text('Alternate app icons are not supported on this device.'),
        findsOneWidget,
      );
    },
  );

  testWidgets(
    'rapid repeated taps coalesce cleanly and leave consistent final state',
    variant: _androidOnly,
    (tester) async {
      final channel = _MockIconChannel(tester, osFront: false);
      final d = await openSettings(tester, channel: channel);
      await bringIntoView(tester, find.byType(AppIconPicker));

      final gate = Completer<void>();
      channel.holdNextSet = gate;

      await tester.tap(find.bySemanticsLabel('App icon: Big front wheel'));
      await tester.pump();
      await tester.tap(find.bySemanticsLabel('App icon: Big rear wheel'));
      await tester.pump();
      await tester.tap(find.bySemanticsLabel('App icon: Big front wheel'));
      await tester.pump();

      gate.complete();
      await tester.pumpAndSettle();

      expect(d.frontWheelIcon, isTrue);
      expect(channel.osFront, isTrue);
      expect(channel.sets, [true]);

      final gate2 = Completer<void>();
      channel.holdNextSet = gate2;
      await tester.tap(find.bySemanticsLabel('App icon: Big rear wheel'));
      await tester.pump();
      await tester.tap(find.bySemanticsLabel('App icon: Big front wheel'));
      await tester.pump();
      await tester.tap(find.bySemanticsLabel('App icon: Big rear wheel'));
      await tester.pump();

      gate2.complete();
      await tester.pumpAndSettle();

      expect(d.frontWheelIcon, isFalse);
      expect(channel.osFront, isFalse);
    },
  );

  for (final (label, size, scale) in [
    ('narrow 320px screen', const Size(320, 568), 1.0),
    ('large 2.0x font scale', const Size(384, 832), 2.0),
  ]) {
    testWidgets(
      'App icon cards fit without overflow on $label',
      variant: _androidOnly,
      (tester) async {
        final channel = _MockIconChannel(tester, osFront: true);
        await openSettings(
          tester,
          channel: channel,
          size: size,
          textScale: scale,
        );
        await bringIntoView(tester, find.byType(AppIconPicker));

        final rear = tester.getRect(
          find.bySemanticsLabel('App icon: Big rear wheel'),
        );
        final front = tester.getRect(
          find.bySemanticsLabel('App icon: Big front wheel'),
        );
        expect(rear.left, greaterThanOrEqualTo(0));
        expect(front.right, lessThanOrEqualTo(size.width));
        expect(rear.right, lessThan(front.left));
        expect(tester.takeException(), isNull);
      },
    );
  }

  for (final (slug, finish, frontIcon) in [
    ('app-icon-glass2-night', Finish.night2, false),
    ('app-icon-glass2-day', Finish.day2, true),
    ('app-icon-instrument', Finish.instrument, true),
  ]) {
    testWidgets(
      'renders App icon section cleanly in $slug',
      variant: _androidOnly,
      (tester) async {
        final frame = GlobalKey();
        final channel = _MockIconChannel(tester, osFront: frontIcon);
        await openSettings(
          tester,
          channel: channel,
          finish: finish,
          frontWheelLogo: frontIcon,
          frameKey: frame,
        );
        await bringIntoView(tester, find.text('Logo'), alignment: 0.06);
        expect(find.text('Logo'), findsOneWidget);
        expect(find.text('App icon'), findsOneWidget);
        expect(find.byType(AppIconPicker), findsOneWidget);
        expect(tester.takeException(), isNull);

        if (preview != null) {
          await settleThumbnails(tester);
          await tester.runAsync(() async {
            final image =
                await (frame.currentContext!.findRenderObject()
                        as RenderRepaintBoundary)
                    .toImage(pixelRatio: 2.5);
            final png = await image.toByteData(format: ui.ImageByteFormat.png);
            await (await File('$preview/$slug.png').create(recursive: true))
                .writeAsBytes(png!.buffer.asUint8List());
            image.dispose();
          });
        }
      },
    );
  }
}
