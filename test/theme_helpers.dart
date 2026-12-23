import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:scooter_key/appearance.dart';
import 'package:scooter_key/scooter.dart';

Future<void> prepareTheme(WidgetTester tester, Dashboard dashboard) async {
  await tester.runAsync(dashboard.prepareAppearance);
  addTearDown(dashboard.dispose);
}

// Image codecs run on the engine, outside the widget test's fake clock.
Future<void> waitForCodec(WidgetTester tester, bool Function() ready) async {
  for (var i = 0; i < 500 && !ready(); i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 10)),
    );
    await tester.pump();
  }
  expect(ready(), isTrue, reason: 'Image decoding timed out');
}

Future<void> settleTheme(
  WidgetTester tester,
  Dashboard d,
  Finish finish,
) async {
  await tester.pump();
  await waitForCodec(tester, () => d.appearance.value == finish);
  await tester.pumpAndSettle();
}

Future<void> settleThumbnails(WidgetTester tester) => waitForCodec(
  tester,
  () => tester
      .widgetList<RawImage>(find.byType(RawImage))
      .every((w) => w.image != null),
);
