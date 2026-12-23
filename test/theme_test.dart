import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:scooter_key/appearance.dart';
import 'package:scooter_key/clay/material.dart';
import 'package:scooter_key/controls/dashboard.dart';
import 'package:scooter_key/controls/latch.dart';
import 'package:scooter_key/controls/picker.dart';
import 'package:scooter_key/glass.dart';
import 'package:scooter_key/glass2/look.dart';
import 'package:scooter_key/glass2/stage.dart';
import 'package:scooter_key/instrument/panel.dart';
import 'package:scooter_key/instrument/parts.dart';
import 'package:scooter_key/main.dart';
import 'package:scooter_key/pocket/sprite.dart';
import 'package:scooter_key/scooter.dart';
import 'package:scooter_key/unlock_slider.dart';

import 'session_test.dart' show MemoryVault;
import 'theme_helpers.dart';

class _Vault extends MemoryVault {
  int reads = 0;
  Completer<void>? writing;
  bool failWrite = false;

  @override
  Future<Preferences> preferences() {
    reads++;
    return super.preferences();
  }

  @override
  Future<void> savePreferences(Preferences value) async {
    if (failWrite) throw StateError("Cannot write settings");
    await writing?.future;
    await super.savePreferences(value);
  }
}

List<ui.Image> trackImages() {
  final images = <ui.Image>[];
  final previous = ui.Image.onCreate;
  ui.Image.onCreate = (image) {
    previous?.call(image);
    images.add(image);
  };
  addTearDown(() => ui.Image.onCreate = previous);
  return images;
}

void expectResources(Dashboard d, Finish finish) {
  expect(d.appearance.value, finish);
  expect(d.preferences.finish, finish);
  if (finish == Finish.night2 || finish == Finish.day2) {
    expect(d.assets, isA<Glass2>());
    expect(
      d.assets!.images.keys,
      unorderedEquals(['light', 'lamps', finish.day ? 'day' : 'glass']),
    );
  } else if (finish == Finish.instrument) {
    expect(d.assets, isA<Machined>());
    expect(d.assets!.images, hasLength(21));
  } else if (finish == Finish.clay) {
    expect(d.assets, isA<ClayParts>());
    expect(
      d.assets!.images.keys,
      unorderedEquals(['iris', 'poppy', 'figures', 'grain']),
    );
  } else if (finish == Finish.pocket) {
    expect(d.assets, isA<PocketParts>());
    expect(d.assets!.images.keys, ['scooter']);
  } else if (!finish.v2) {
    expect(d.assets, isNull);
    final plate = GlassPlate();
    expect(plate.shader, isNotNull);
    plate.dispose();
  }
  expect(d.assets?.images.values.any((i) => i.debugDisposed), isNot(true));
}

Future<Dashboard> open(WidgetTester tester, Finish finish) async {
  final vault = _Vault()..settings = Preferences(finish: finish).encode();
  final d = Dashboard(vault: vault);
  await prepareTheme(tester, d);
  await tester.pumpWidget(ScooterApp(d));
  await tester.pumpAndSettle();
  expect(vault.reads, 1);
  return d;
}

void main() {
  for (final finish in Finish.values) {
    testWidgets('startup decodes only ${finish.name}', (tester) async {
      final images = trackImages();
      final vault = _Vault()..settings = Preferences(finish: finish).encode();
      final d = Dashboard(vault: vault);
      await prepareTheme(tester, d);
      expectResources(d, finish);
      expect(images, unorderedEquals(d.assets?.images.values ?? <ui.Image>[]));
      await tester.pumpWidget(ScooterApp(d));
      await tester.pumpAndSettle();
      expect(vault.reads, 1);
      expect(find.text('Try demo mode'), findsOneWidget);
    });
  }

  testWidgets('corrupt display settings do not block the key screen', (
    tester,
  ) async {
    final vault = _Vault()..settings = '{"finish":"instrument",';
    final d = Dashboard(vault: vault);
    await prepareTheme(tester, d);
    await tester.pumpWidget(ScooterApp(d));
    await tester.pumpAndSettle();
    expectResources(d, Finish.night2);
    expect(vault.reads, 1);
    expect(d.error, isNull);
    expect(find.text('Sign in with Xiaomi'), findsOneWidget);
  });

  testWidgets('all finishes in both directions retire only replaced images', (
    tester,
  ) async {
    final d = await open(tester, Finish.night2);
    await tester.ensureVisible(find.text('Try demo mode'));
    await tester.tap(find.text('Try demo mode'));
    await tester.pumpAndSettle();
    for (final f in [
      ...Finish.values.skip(1),
      ...Finish.values.reversed.skip(1),
    ]) {
      final previous = d.assets?.images.values.toList() ?? <ui.Image>[];
      final light = d.assets?.images['light'];
      final save = d.savePreferences(Preferences(finish: f));
      await settleTheme(tester, d, f);
      await save;
      expectResources(d, f);
      expect(previous.every((image) => image.debugDisposed), isTrue);
      if (light != null && d.assets is Glass2) {
        expect(d.assets!.images['light']!.isCloneOf(light), isTrue);
      }
      expect(
        find.byType(Stage),
        d.assets is Glass2 ? findsOneWidget : findsNothing,
      );
      expect(
        find.byType(InstrumentPanel),
        d.assets is Machined ? findsOneWidget : findsNothing,
      );
      expect(find.byType(UnlockSlider), f.v2 ? findsNothing : findsOneWidget);
      expect(tester.takeException(), isNull);
    }
  });

  testWidgets('old painters keep their images until the replacement frame', (
    tester,
  ) async {
    final d = await open(tester, Finish.instrument);
    await tester.runAsync(loadGlass);
    final previous = d.assets!.images.values.toList();
    final save = d.savePreferences(const Preferences(finish: Finish.original));
    await tester.idle();
    await save;
    expectResources(d, Finish.original);
    expect(previous.every((i) => !i.debugDisposed), isTrue);
    expect(find.byType(LatchDashboard), findsOneWidget);
    await tester.pump();
    expect(previous.every((i) => i.debugDisposed), isTrue);
    expect(find.byType(LatchDashboard), findsNothing);
  });

  testWidgets('superseded loads never appear or outlive the last choice', (
    tester,
  ) async {
    final d = await open(tester, Finish.night2);
    final vault = d.vault as _Vault;
    final seen = <Finish>[];
    d.appearance.addListener(() => seen.add(d.appearance.value));
    final images = trackImages();
    final gate = vault.writing = Completer<void>();
    final first = d.savePreferences(
      const Preferences(finish: Finish.instrument),
    );
    await waitForCodec(tester, () => images.length >= 21);
    expectResources(d, Finish.night2);
    final pending = [
      first,
      for (final f in [
        Finish.original,
        Finish.instrument,
        Finish.light,
        Finish.day2,
      ])
        d.savePreferences(Preferences(finish: f)),
    ];
    gate.complete();
    await settleTheme(tester, d, Finish.day2);
    await Future.wait(pending);
    expect(seen, [Finish.day2]);
    expectResources(d, Finish.day2);
    expect((await vault.preferences()).finish, Finish.day2);
    expect(images.take(21).every((i) => i.debugDisposed), isTrue);
  });

  testWidgets('returning to the active finish during decode keeps its images', (
    tester,
  ) async {
    final d = await open(tester, Finish.night2);
    final active = d.assets;
    final images = trackImages();
    final first = d.savePreferences(
      const Preferences(finish: Finish.instrument),
    );
    await tester.idle();
    final last = d.savePreferences(
      const Preferences(finish: Finish.night2, divider: 3),
    );
    var done = false;
    final saves = Future.wait([first, last]).then((_) => done = true);
    await waitForCodec(tester, () => done);
    await saves;
    expect(images, hasLength(21));
    expect(images.every((image) => image.debugDisposed), isTrue);
    expect(d.assets, same(active));
    expectResources(d, Finish.night2);
    expect(d.preferences.divider, 3);
    expect((await d.vault.preferences()).finish, Finish.night2);
  });

  testWidgets(
    'a failed write releases the candidate and leaves the picker usable',
    (tester) async {
      final d = await open(tester, Finish.night2);
      final vault = d.vault as _Vault;
      final active = d.assets;
      vault.failWrite = true;
      await tester.tap(find.byTooltip('Settings'));
      await tester.pumpAndSettle();
      await settleThumbnails(tester);
      final images = trackImages();
      await tester.tap(find.text('Instrument'));
      await waitForCodec(
        tester,
        () => find
            .textContaining('Could not save settings')
            .evaluate()
            .isNotEmpty,
      );
      final scooter = images.where(
        (image) => image.width == 1047 && image.height == 1035,
      );
      expect(scooter, hasLength(1));
      expect(scooter.single.debugDisposed, isTrue);
      expect(d.assets, same(active));
      expectResources(d, Finish.night2);
      expect(
        tester.widget<ThemePicker>(find.byType(ThemePicker)).value,
        Finish.night2,
      );
      vault.failWrite = false;
      await tester.tap(find.text('Instrument'));
      await settleTheme(tester, d, Finish.instrument);
      expectResources(d, Finish.instrument);
    },
  );

  for (final finish in [
    Finish.night2,
    Finish.day2,
    Finish.instrument,
    Finish.clay,
    Finish.pocket,
  ]) {
    testWidgets(
      '${finish.name} picker uses thumbnails and never loads another skin',
      (tester) async {
        final d = await open(tester, finish);
        final assets = d.assets;
        final images = trackImages();
        await tester.tap(find.byTooltip('Settings'));
        await tester.pumpAndSettle();
        await settleThumbnails(tester);
        expect(d.assets, same(assets));
        final previews = tester.widgetList<Image>(
          find.descendant(
            of: find.byType(ThemePicker),
            matching: find.byType(Image),
          ),
        );
        expect(previews.map((w) => (w.image as AssetImage).assetName), [
          for (final entry in Finish.cards)
            entry.variant(finish == Finish.day2).thumbnail,
        ]);
        // The full scooter and light maps are taller than every preview and label.
        expect(images.where((i) => i.height > 900), isEmpty);
        expect(tester.takeException(), isNull);
      },
    );
    testWidgets('${finish.name} locked latch exposes no tap to unlock', (
      tester,
    ) async {
      final d = await open(tester, finish);
      await tester.ensureVisible(find.text('Try demo mode'));
      await tester.tap(find.text('Try demo mode'));
      await tester.pumpAndSettle();
      final latch = find.byType(Latch);
      expect(
        tester
            .getSemantics(latch)
            .getSemanticsData()
            .hasAction(ui.SemanticsAction.tap),
        isFalse,
      );
      await tester.tap(latch);
      await tester.pumpAndSettle();
      expect(d.data!.locked, isTrue);
    });
  }
}
