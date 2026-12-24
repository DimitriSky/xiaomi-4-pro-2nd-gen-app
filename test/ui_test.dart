import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:scooter_key/main.dart';
import 'package:scooter_key/art.dart';
import 'package:scooter_key/appearance.dart';
import 'package:scooter_key/glass.dart';
import 'package:scooter_key/protocol.dart';
import 'package:scooter_key/scooter.dart';
import 'package:scooter_key/unlock_slider.dart';
import 'package:scooter_key/xiaomi_auth.dart';

import 'session_test.dart' show FakeRadio, MemoryVault, Peripheral;

/// These tests describe the first glass theme. See glass2_test for Glass v2.
MemoryVault classic() =>
    MemoryVault()..settings = '{"finish":"dark","look":3,"showBattery":true}';

class FakeXiaomiDriver implements XiaomiSignInDriver {
  FakeXiaomiDriver({
    this.result = const [],
    this.error,
    this.waitForever = false,
  });

  final List<OwnedScooter> result;
  final XiaomiAuthException? error;
  final bool waitForever;
  Completer<List<OwnedScooter>>? _pending;

  @override
  Future<List<OwnedScooter>> signInWithBrowser({
    void Function(QrLoginSession)? onSessionReady,
    void Function(String)? onStage,
    Duration? timeout,
  }) async {
    if (waitForever) {
      _pending = Completer<List<OwnedScooter>>();
      return _pending!.future;
    }
    if (error != null) throw error!;
    return result;
  }

  @override
  Future<void> cancel() async {
    if (_pending != null && !_pending!.isCompleted) {
      _pending!.completeError(
        const XiaomiAuthException(
          XiaomiAuthErrorKind.cancelled,
          'Xiaomi sign-in was cancelled.',
        ),
      );
    }
  }
}

void main() {
  test('odometer has no padded wheels and keeps one tenths digit', () {
    expect(odometerDigits(624.1), '6241');
    expect(odometerDigits(4902.6), '49026');
    expect(odometerDigits(0.4), '04');
    expect(odometerDigits(9.99), '100');
  });
  final preview = Platform.environment['SCOOTER_PREVIEW'];
  setUpAll(loadGlass);
  if (preview != null) {
    setUpAll(() async {
      for (final font in ['Roboto', 'MaterialIcons']) {
        final path = font == 'Roboto'
            ? 'engine/src/flutter/txt/third_party/fonts/Roboto-Regular.ttf'
            : 'bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf';
        final file = File('${Platform.environment["FLUTTER_ROOT"]}/$path');
        if (file.existsSync()) {
          await (FontLoader(font)..addFont(
                Future.value(ByteData.sublistView(file.readAsBytesSync())),
              ))
              .load();
        }
      }
    });
  }

  testWidgets('glass tap, rippling fill, verified sweep and return to rest', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 160);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    final key = GlobalKey();
    int taps = 0;
    Future<void> show(double fill, bool locked, {bool succeeded = true}) =>
        tester.pumpWidget(
          MaterialApp(
            home: Material(
              color: const Color(0xff101412),
              child: RepaintBoundary(
                key: key,
                child: Center(
                  child: SizedBox(
                    width: 346,
                    child: GlassConfirmation(
                      verified: locked,
                      succeeded: succeeded,
                      busy: fill > 0,
                      child: GlassButton(
                        onPressed: fill > 0
                            ? null
                            : () {
                                taps++;
                              },
                        label: fill > 0 ? 'Please wait…' : 'Lock motor',
                        icon: Icons.lock_outline_rounded,
                        progress: fill,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
    Future<void> snapshot(String name) async {
      if (preview == null) return;
      await tester.runAsync(() async {
        final image =
            await (key.currentContext!.findRenderObject()
                    as RenderRepaintBoundary)
                .toImage();
        final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
        await File('$preview/$name.png')
            .writeAsBytes(bytes!.buffer.asUint8List());
        image.dispose();
      });
    }

    await show(0, false);
    final touch = await tester.startGesture(const Offset(68, 62));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 65));
    await snapshot('pressed');
    await touch.up();
    expect(taps, 1);
    await show(.68, false);
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump(const Duration(milliseconds: 100));
    await snapshot('wave');
    await tester.tap(find.byType(GlassButton));
    expect(taps, 1);
    await show(0, true);
    await tester.pump(const Duration(milliseconds: 110));
    await tester.pump(const Duration(milliseconds: 50));
    await tester.pump(const Duration(milliseconds: 50));
    double fill() => tester
        .widgetList<CustomPaint>(find.byType(CustomPaint))
        .map((paint) => paint.painter)
        .whereType<GlassLens>()
        .first
        .fill;
    expect(fill(), 1);
    final halo = tester
        .widgetList<CustomPaint>(find.byType(CustomPaint))
        .map((paint) => paint.painter)
        .whereType<GlassHalo>()
        .single;
    expect(halo.glow, greaterThan(.8));
    expect(halo.tone, ConfirmationTone.locked);
    expect(tester.getSize(find.byType(GlassConfirmation)), const Size(346, 96));
    await snapshot('success');
    await tester.pumpAndSettle();
    expect(tester.binding.hasScheduledFrame, isFalse);
    await show(.68, false);
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    final reached = fill();
    expect(reached, greaterThan(.5));
    await show(0, false, succeeded: false);
    await tester.pump(const Duration(milliseconds: 50));
    expect(fill(), inExclusiveRange(0, reached));
    await tester.pumpAndSettle();
    expect(fill(), 0);
  });

  testWidgets(
    'dashboard scrolls behind the system bar while controls stay inset',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(360, 630);
      tester.view.viewPadding = const FakeViewPadding(top: 32, bottom: 24);
      tester.view.padding = tester.view.viewPadding;
      addTearDown(tester.view.reset);
      final d = Dashboard(vault: classic());
      await tester.pumpWidget(ScooterApp(d));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Try demo mode'));
      await tester.tap(find.text('Try demo mode'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 160));
      final gauge = tester
          .widgetList<CustomPaint>(find.byType(CustomPaint))
          .map((paint) => paint.painter)
          .whereType<ScooterArt>()
          .single;
      expect(gauge.reveal, inExclusiveRange(0, 1));
      await tester.pumpAndSettle();
      expect(
        tester.getBottomLeft(find.byType(SingleChildScrollView).first).dy,
        630,
      );
      final lock = tester.getRect(find.byType(UnlockSlider));
      expect(lock.bottom, 630 - 24 - 12);
      expect(tester.getTopLeft(find.text('ScooterKey')).dy, greaterThan(32));
      await tester.drag(
        find.byType(SingleChildScrollView).first,
        const Offset(0, -240),
      );
      await tester.pumpAndSettle();
      expect(tester.getRect(find.byType(UnlockSlider)), lock);
      expect(tester.getBottomLeft(find.text('Cycles')).dy, lessThan(lock.top));
    },
  );

  for (final size in [
    const Size(390, 820),
    const Size(320, 568),
    const Size(780, 390),
  ]) {
    testWidgets('preview, Xiaomi sign-in and advanced setup on $size', (
      tester,
    ) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = size;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final d = Dashboard(vault: classic());
      final key = GlobalKey();
      await tester.pumpWidget(RepaintBoundary(key: key, child: ScooterApp(d)));
      await tester.pumpAndSettle();
      Future<void> capture(String name) async {
        if (preview == null || size.width != 390) return;
        await tester.runAsync(() async {
          final image =
              await (key.currentContext!.findRenderObject()
                      as RenderRepaintBoundary)
                  .toImage();
          final png = await image.toByteData(format: ui.ImageByteFormat.png);
          await File('$preview/$name.png')
              .writeAsBytes(png!.buffer.asUint8List());
          image.dispose();
        });
      }

      Future<void> tap(String text) async {
        await tester.ensureVisible(find.text(text));
        await tester.pumpAndSettle();
        await tester.tap(find.text(text));
        await tester.pumpAndSettle();
      }

      expect(find.text('Sign in with Xiaomi'), findsOneWidget);
      expect(find.text('Advanced setup'), findsOneWidget);
      await capture('welcome');
      await tap('Try demo mode');
      expect(find.text('Locked'), findsOneWidget);
      expect(find.text('Slide to unlock'), findsOneWidget);
      expect(find.text('4 Pro (2nd Gen)'), findsNothing);
      expect(find.text('DEMO   /   SIMULATED'), findsNothing);
      expect(find.text('Not charging'), findsNothing);
      expect(find.textContaining(' ·  19.1 km'), findsNothing);
      final art = tester
          .widgetList<CustomPaint>(find.byType(CustomPaint))
          .map((x) => x.painter)
          .whereType<ScooterArt>()
          .single;
      expect(art.charging, isTrue);
      expect(art.battery, 84);
      expect(art.total, 624.1);
      expect(art.reveal, 1);
      expect(
        tester.widget<GlassConfirmation>(find.byType(GlassConfirmation)).light,
        unlockGreen,
      );
      await capture('dashboard');
      if (size.width == 390) {
        await tester.tap(find.byTooltip('Settings'));
        await tester.pumpAndSettle();
        await capture('settings');
        await tap('Light glass');
        expect(d.preferences.finish, Finish.light);
        await capture('light-settings');
        await tester.scrollUntilVisible(
          find.text('Play unlock'),
          140,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.pumpAndSettle();
        await capture('sounds');
        await tester.pageBack();
        await tester.pumpAndSettle();
        await capture('light');
        await tester.tap(find.byTooltip('Settings'));
        await tester.pumpAndSettle();
        await tap('Original');
        expect(d.preferences.finish, Finish.original);
        await tester.pageBack();
        await tester.pumpAndSettle();
        await capture('original');
        await tester.tap(find.byTooltip('Settings'));
        await tester.pumpAndSettle();
        await tap('Dark glass');
        expect(d.preferences.finish, Finish.dark);
        await tester.pageBack();
        await tester.pumpAndSettle();
      }
      final title = find.text('ScooterKey');
      final top = tester.getRect(title);
      final bottom = tester.getRect(find.byType(UnlockSlider));
      expect(bottom.height, glassHeight);
      expect(bottom.bottom, size.height - 12);
      if (size.height < 600) {
        final body = find.byType(SingleChildScrollView).first;
        final scroll = tester.state<ScrollableState>(
          find.descendant(of: body, matching: find.byType(Scrollable)).first,
        );
        expect(scroll.position.maxScrollExtent, greaterThan(0));
        scroll.position.jumpTo(scroll.position.maxScrollExtent);
        await tester.pumpAndSettle();
        expect(tester.getRect(title), top);
        expect(tester.getRect(find.byType(UnlockSlider)), bottom);
      }

      // Slide to unlock motor.
      final slider = find.byType(UnlockSlider);
      await tester.ensureVisible(slider);
      await tester.pumpAndSettle();
      final track = tester.getRect(slider);
      final handleStart = Offset(track.left + 32, track.center.dy);
      final drag = await tester.startGesture(handleStart);
      await drag.moveBy(Offset(track.width * .22, 0));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 75));
      await capture('drag');
      await drag.moveBy(Offset(track.width * .50, 0));
      await tester.pump();
      await drag.up();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 80));
      final blue = tester
          .widgetList<CustomPaint>(find.byType(CustomPaint))
          .map((p) => p.painter)
          .whereType<GlassHalo>()
          .single;
      expect(blue.tone, ConfirmationTone.unlocked);
      expect(blue.glow, greaterThan(.6));
      expect(
        tester.widget<GlassButton>(find.byType(GlassButton)).tone,
        blue.tone,
      );
      await capture('unlock-success');
      await tester.pumpAndSettle();

      expect(find.text('Unlocked'), findsOneWidget);
      expect(tester.getRect(find.byType(GlassButton)), bottom);
      expect(
        tester.widget<GlassConfirmation>(find.byType(GlassConfirmation)).light,
        lockBlue,
      );
      await capture('unlocked');
      if (size.width == 390) {
        await tester.tap(find.byTooltip('Settings'));
        await tester.pumpAndSettle();
        await tap('Light glass');
        await tester.pageBack();
        await tester.pumpAndSettle();
        await capture('light-unlocked');
        await tester.tap(find.byTooltip('Settings'));
        await tester.pumpAndSettle();
        await tap('Dark glass');
        await tester.pageBack();
        await tester.pumpAndSettle();
      }
      // Lock motor remains a regular button.
      await tester.tap(find.text('Lock motor'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 750));
      final arriving = tester.state(slider);
      final handle = find.byWidgetPredicate(
        (widget) =>
            widget is CustomPaint &&
            widget.painter is GlassLens &&
            (widget.painter as GlassLens).slider,
      );
      final center = tester.getCenter(handle);
      final scaledWidth =
          tester.getTopRight(handle).dx - tester.getTopLeft(handle).dx;
      await tester.pump(const Duration(milliseconds: 115));
      expect(tester.getCenter(handle).dx, closeTo(center.dx, .01));
      expect(
        tester.getTopRight(handle).dx - tester.getTopLeft(handle).dx,
        greaterThan(scaledWidth),
      );
      await tester.pumpAndSettle();
      expect(tester.state(slider), same(arriving));
      expect(tester.getCenter(handle).dx, closeTo(center.dx, .01));
      expect(tester.getRect(slider), bottom);
      expect(d.data!.locked, true);
      expect(find.text('Slide to unlock'), findsOneWidget);
      await tap('Exit demo');
      expect(d.data, isNull);
      await tap('Advanced setup');
      await capture('setup');
      await tap('Verify & connect');
      expect(find.textContaining('Check your 64-character'), findsOneWidget);
      expect(d.device, isNull);
    });
  }

  testWidgets(
    'Xiaomi browser flow selects scooter, skips PIN for encrypt_type 0 and connects over BLE on compact 320x568 screen',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(320, 568);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final plainKeyHex = 'cd' * 32;
      final peripheral = Peripheral(owner: OwnerKey.plain(plainKeyHex));
      final radio = FakeRadio(peripheral: peripheral);
      final vault = classic();
      final d = Dashboard(radio: radio, vault: vault);
      final driver = FakeXiaomiDriver(
        result: [
          OwnedScooter(
            did: '101',
            name: 'City 4 Pro',
            mac: '2C:19:5C:AA:BB:01',
            keyHex: plainKeyHex,
            keyFormat: KeyFormat.plain,
          ),
          OwnedScooter(
            did: '102',
            name: 'Protected 4 Pro',
            mac: '2C:19:5C:AA:BB:02',
            keyHex: 'aa' * 32,
            keyFormat: KeyFormat.pinEncrypted,
          ),
        ],
      );

      await tester.pumpWidget(ScooterApp(d, authDriver: driver));
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.text('Sign in with Xiaomi'));
      await tester.tap(find.text('Sign in with Xiaomi'));
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.text('Continue in browser'));
      await tester.tap(find.text('Continue in browser'));
      await tester.pumpAndSettle();

      // Pushed onto a dedicated Compatible scooters screen without browser sign-in or Other ways.
      expect(find.byType(CompatibleScootersScreen), findsOneWidget);
      expect(find.text('Compatible scooters'), findsOneWidget);
      expect(find.text('Continue in browser'), findsNothing);
      expect(find.text('Other ways'), findsNothing);
      expect(find.text('City 4 Pro'), findsOneWidget);
      expect(find.text('Protected 4 Pro'), findsOneWidget);
      expect(find.text('Scooter PIN'), findsNothing);

      // Going back returns to Sign in with Xiaomi cleanly, then re-signing in pushes Screen 2 again.
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.byType(CompatibleScootersScreen), findsNothing);
      expect(find.text('Continue in browser'), findsOneWidget);

      await tester.ensureVisible(find.text('Continue in browser'));
      await tester.tap(find.text('Continue in browser'));
      await tester.pumpAndSettle();
      expect(find.byType(CompatibleScootersScreen), findsOneWidget);
      expect(find.text('Continue in browser'), findsNothing);
      expect(find.text('Other ways'), findsNothing);

      // Selecting the type 1 scooter reveals the PIN field; switching back hides it.
      await tester.ensureVisible(find.text('Protected 4 Pro'));
      await tester.tap(find.text('Protected 4 Pro'));
      await tester.pumpAndSettle();
      expect(find.text('Scooter PIN'), findsOneWidget);

      await tester.ensureVisible(find.text('City 4 Pro'));
      await tester.tap(find.text('City 4 Pro'));
      await tester.pumpAndSettle();
      expect(find.text('Scooter PIN'), findsNothing);

      await tester.ensureVisible(find.text('Verify & connect'));
      await tester.tap(find.text('Verify & connect'));
      await tester.pumpAndSettle();
      await tester.pump(const Duration(seconds: 2));
      await tester.pumpAndSettle();

      expect(d.paired, true);
      expect(d.scooterName, 'City 4 Pro');
      expect(vault.saved?.key.format, KeyFormat.plain);
      expect(vault.saved?.mac, '2C:19:5C:AA:BB:01');
      expect(find.text('Unlocked'), findsOneWidget);
      await d.release();
    },
  );

  testWidgets(
    'Xiaomi browser cancellation and JSON owner import work cleanly',
    (tester) async {
      final plainKeyHex = 'ef' * 32;
      final peripheral = Peripheral(owner: OwnerKey.plain(plainKeyHex));
      final radio = FakeRadio(peripheral: peripheral);
      final vault = classic();
      final d = Dashboard(radio: radio, vault: vault);
      final driver = FakeXiaomiDriver(waitForever: true);

      await tester.pumpWidget(ScooterApp(d, authDriver: driver));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Sign in with Xiaomi'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Continue in browser'));
      await tester.pump();
      expect(find.text('Cancel sign-in'), findsOneWidget);

      await tester.tap(find.text('Cancel sign-in'));
      await tester.pumpAndSettle();
      expect(find.textContaining('cancelled'), findsOneWidget);

      await tester.enterText(
        find.widgetWithText(TextField, 'Owner key JSON or .env'),
        '{"key":"$plainKeyHex","encrypt_type":0,"name":"Imported 4 Pro"}',
      );
      await tester.ensureVisible(find.text('Load scooter data'));
      await tester.tap(find.text('Load scooter data'));
      await tester.pumpAndSettle();

      expect(find.byType(CompatibleScootersScreen), findsOneWidget);
      expect(find.text('Continue in browser'), findsNothing);
      expect(find.text('Other ways'), findsNothing);
      expect(find.text('Imported 4 Pro'), findsOneWidget);
      await tester.ensureVisible(find.text('Verify & connect'));
      await tester.tap(find.text('Verify & connect'));
      await tester.pumpAndSettle();
      await tester.pump(const Duration(seconds: 2));
      await tester.pumpAndSettle();

      expect(d.paired, true);
      expect(d.scooterName, 'Imported 4 Pro');
      expect(vault.saved?.key.format, KeyFormat.plain);
      await d.release();
    },
  );

  testWidgets(
    'UnlockSlider cancels below threshold, unlocks past threshold, and plays magnetic sounds & haptics',
    variant: TargetPlatformVariant.only(TargetPlatform.android),
    (tester) async {
      final calls = <MethodCall>[];
      final haptics = <MethodCall>[];
      const feedbackChannel = MethodChannel('scooter/feedback');
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        feedbackChannel,
        (call) async {
          calls.add(call);
          return null;
        },
      );
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async {
          if (call.method == 'HapticFeedback.vibrate') haptics.add(call);
          return null;
        },
      );
      addTearDown(() {
        tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          feedbackChannel,
          null,
        );
        tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          null,
        );
      });

      final d = Dashboard(vault: classic());
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(390, 820);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(ScooterApp(d));
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.text('Try demo mode'));
      await tester.tap(find.text('Try demo mode'));
      await tester.pumpAndSettle();
      expect(d.data!.locked, true);

      // Button click produced magnetic stage sound + haptic.
      expect(
        calls.any(
          (c) => c.method == 'sound' && (c.arguments as Map)['kind'] == 'stage',
        ),
        isTrue,
      );
      expect(haptics, isNotEmpty);
      calls.clear();
      haptics.clear();

      // Short drag (< 70%) springs back without unlocking and plays touch + land.
      final slider = find.byType(UnlockSlider);
      final track = tester.getRect(slider);
      final travel = track.width / 2 - 8;
      final shortDrag = await tester.startGesture(
        Offset(track.left + 32, track.center.dy),
      );
      await shortDrag.moveBy(Offset(travel * 0.65, 0));
      await tester.pump(const Duration(milliseconds: 50));
      await shortDrag.up();
      await tester.pumpAndSettle();

      expect(d.data!.locked, true);
      expect(
        calls.any(
          (c) => c.method == 'sound' && (c.arguments as Map)['kind'] == 'touch',
        ),
        isTrue,
      );
      expect(
        calls.any(
          (c) => c.method == 'sound' && (c.arguments as Map)['kind'] == 'tick',
        ),
        isTrue,
      );
      expect(
        calls.any(
          (c) => c.method == 'sound' && (c.arguments as Map)['kind'] == 'land',
        ),
        isTrue,
      );

      // The gesture arms first. The simulated motor then confirms the change.
      calls.clear();
      final fullDrag = await tester.startGesture(
        Offset(track.left + 32, track.center.dy),
      );
      await fullDrag.moveBy(Offset(travel * 0.45, 0));
      await tester.pump(const Duration(milliseconds: 40));
      await fullDrag.moveBy(Offset(travel * 0.45, 0));
      await tester.pump(const Duration(milliseconds: 40));
      await fullDrag.up();
      await tester.pumpAndSettle();

      expect(d.data!.locked, false);
      expect(
        calls.any(
          (c) => c.method == 'sound' && (c.arguments as Map)['kind'] == 'snap',
        ),
        isTrue,
      );
      expect(
        calls.any(
          (c) =>
              c.method == 'sound' && (c.arguments as Map)['kind'] == 'unlock',
        ),
        isTrue,
      );
      expect(calls.any((c) => c.method == 'confirmUnlock'), isTrue);

      // Regular Lock motor button plays stage sound and locks again.
      calls.clear();
      await tester.tap(find.text('Lock motor'));
      await tester.pumpAndSettle();
      expect(
        calls.where(
          (c) => c.method == 'sound' && (c.arguments as Map)['kind'] == 'lock',
        ),
        hasLength(1),
      );
      expect(d.data!.locked, true);
      expect(
        calls.any(
          (c) => c.method == 'sound' && (c.arguments as Map)['kind'] == 'stage',
        ),
        isTrue,
      );
    },
  );
}
