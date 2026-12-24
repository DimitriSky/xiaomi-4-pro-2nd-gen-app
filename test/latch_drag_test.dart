import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:scooter_key/appearance.dart';
import 'package:scooter_key/controls/latch.dart';
import 'package:scooter_key/glass2/look.dart';

void main() {
  late Glass2 assets;
  setUpAll(() async {
    assets = await Glass2.load(false, null);
  });
  tearDownAll(() => assets.dispose());
  late ValueNotifier<double> progress;
  late int locks, unlocks;
  setUp(() {
    progress = ValueNotifier(0.0);
    locks = unlocks = 0;
  });
  tearDown(() => progress.dispose());

  Widget host(bool? locked, {bool wide = false, bool fill = false}) =>
      Appearance(
        Finish.night2,
        assets: assets,
        child: MaterialApp(
          home: Center(
            child: SizedBox(
              width: 344,
              child: Latch(
                locked: locked,
                busy: false,
                reading: false,
                stage: null,
                succeeded: true,
                drag: progress,
                wideHandle: wide,
                fillUnlocked: fill,
                onUnlock: () => unlocks++,
                onLock: () => locks++,
                onReconnect: () => fail('Unexpected reconnect'),
              ),
            ),
          ),
        ),
      );

  // Start a real confirmation animation, then take the handle just before
  // its halo disappears. The control run uses the same path after it fades.
  Future<Rect> show(
    WidgetTester tester, {
    bool locked = true,
    bool wide = false,
    bool duringFlash = true,
  }) async {
    await tester.pumpWidget(host(!locked, wide: wide));
    await tester.pumpAndSettle();
    await tester.pumpWidget(host(locked, wide: wide));
    await tester.pump();
    if (duringFlash) {
      await tester.pump(const Duration(milliseconds: 1350));
    } else {
      await tester.pumpAndSettle();
    }
    expect(tester.state<LatchState>(find.byType(Latch)).glow > 0, duringFlash);
    return tester.getRect(find.byType(Latch));
  }

  double handle(WidgetTester tester) => tester
      .widgetList<CustomPaint>(find.byType(CustomPaint))
      .map((w) => w.painter)
      .whereType<Padlock>()
      .single
      .open;

  for (final wide in [false, true]) {
    for (final duringFlash in [false, true]) {
      for (final below in [false, true]) {
        testWidgets(
          '${wide ? "Wide" : "Round"} handle follows one finger '
          '${below ? "below the bar" : "inside the bar"} '
          '${duringFlash ? "as the halo disappears" : "after the halo fades"}',
          (tester) async {
            final bar = await show(
              tester,
              wide: wide,
              duringFlash: duringFlash,
            );
            final start = Offset(bar.left + 42, bar.bottom - 14);
            final travel = wide ? (bar.width - 12) / 2 : bar.width - bar.height;
            final finger = await tester.startGesture(start);
            await finger.moveBy(Offset(travel * .35, below ? 20 : 0));
            await tester.pump(const Duration(milliseconds: 50));
            expect(progress.value, closeTo(.35, .001));
            await tester.pump(const Duration(milliseconds: 150));
            expect(tester.state<LatchState>(find.byType(Latch)).glow, 0);
            await finger.moveTo(start + Offset(travel * .85, below ? 32 : 0));
            await tester.pumpAndSettle();
            expect(progress.value, closeTo(.85, .001));
            expect(handle(tester), closeTo(.85, .001));
            expect(unlocks, 0);
            await finger.up();
            await tester.pumpAndSettle();
            expect(unlocks, 1);
            expect(locks, 0);
          },
        );
      }
    }
  }

  for (final cancel in [false, true]) {
    testWidgets(
      '${cancel ? "Cancelled" : "Short"} drag across halo removal resets and can be retried',
      (tester) async {
        final bar = await show(tester);
        final start = Offset(bar.left + 42, bar.bottom - 6);
        final travel = bar.width - bar.height;
        final finger = await tester.startGesture(start);
        await finger.moveBy(Offset(travel * (cancel ? .85 : .55), 22));
        await tester.pump(const Duration(milliseconds: 200));
        if (cancel) {
          await finger.cancel();
        } else {
          await finger.up();
        }
        await tester.pumpAndSettle();
        expect(progress.value, 0);
        expect(handle(tester), 0);
        expect(unlocks, 0);
        await tester.dragFrom(start, Offset(travel * .85, 24));
        await tester.pumpAndSettle();
        expect(unlocks, 1);
        // A lost pointer-up also used to disable subsequent taps on the
        // full-width lock button.
        await tester.pumpWidget(host(false, fill: true));
        await tester.pumpAndSettle();
        await tester.tapAt(bar.center);
        await tester.pumpAndSettle();
        expect(locks, 1);
      },
    );
  }

  testWidgets('Reverse slide survives the end of unlock confirmation', (
    tester,
  ) async {
    final bar = await show(tester, locked: false);
    final start = Offset(bar.right - 42, bar.bottom - 8);
    final travel = bar.width - bar.height;
    final finger = await tester.startGesture(start);
    await finger.moveBy(Offset(-travel * .4, 12));
    await tester.pump(const Duration(milliseconds: 200));
    await finger.moveBy(Offset(-travel * .45, 9));
    await tester.pumpAndSettle();
    expect(handle(tester), closeTo(.15, .001));
    expect(locks, 0);
    await finger.up();
    await tester.pumpAndSettle();
    expect(locks, 1);
    expect(unlocks, 0);
  });

  testWidgets(
    'A new motor state invalidates a held drag without triggering a command',
    (tester) async {
      final bar = await show(tester, duringFlash: false);
      final finger = await tester.startGesture(
        Offset(bar.left + 42, bar.center.dy),
      );
      await finger.moveBy(Offset((bar.width - bar.height) * .9, 0));
      await tester.pump();
      await tester.pumpWidget(host(false));
      await finger.up();
      await tester.pumpAndSettle();
      expect(locks, 0);
      expect(unlocks, 0);
      expect(handle(tester), 1);
    },
  );

  testWidgets('A wide grip held through a status change needs a fresh touch', (
    tester,
  ) async {
    final bar = await show(tester, wide: true, duringFlash: false);
    // Both wide grip hit areas include the middle of the bar. No movement yet.
    final finger = await tester.startGesture(bar.center);
    await tester.pumpWidget(host(false, wide: true));
    await finger.moveBy(const Offset(-145, 5));
    await finger.up();
    await tester.pumpAndSettle();
    expect(locks, 0);
    expect(unlocks, 0);
    await tester.dragFrom(bar.center, const Offset(-145, 0));
    await tester.pumpAndSettle();
    expect(locks, 1);
  });

  testWidgets(
    'Unlocked slider ignores tap and nudges left unless fillUnlocked is on',
    (tester) async {
      final bar = await show(tester, locked: false, duringFlash: false);
      final rightGrip = Offset(bar.right - 42, bar.center.dy);
      await tester.tapAt(rightGrip);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 60));
      expect(handle(tester), lessThan(1));
      await tester.pumpAndSettle();
      expect(locks, 0);
      expect(handle(tester), closeTo(1, .001));

      // Dragging left locks the unlocked slider.
      await tester.dragFrom(
        rightGrip,
        Offset(-(bar.width - bar.height) * .85, 0),
      );
      await tester.pumpAndSettle();
      expect(locks, 1);

      // With fillUnlocked enabled, a simple tap locks immediately.
      await tester.pumpWidget(host(true, fill: true));
      await tester.pumpWidget(host(false, fill: true));
      await tester.pumpAndSettle();
      await tester.tapAt(bar.center);
      await tester.pumpAndSettle();
      expect(locks, 2);
    },
  );

  testWidgets('A swipe immediately after the hint tap takes over the handle', (
    tester,
  ) async {
    final bar = await show(tester, duringFlash: false);
    final grip = Offset(bar.left + 42, bar.center.dy);
    await tester.tapAt(grip);
    await tester.pump(const Duration(milliseconds: 10));
    final finger = await tester.startGesture(grip);
    await finger.moveBy(Offset((bar.width - bar.height) * .7, 0));
    await tester.pump(const Duration(milliseconds: 16));
    await tester.pump(const Duration(milliseconds: 32));
    final position = handle(tester);
    await finger.cancel();
    await tester.pumpAndSettle();
    expect(position, greaterThan(.2));
    expect(unlocks, 0);
  });
}
