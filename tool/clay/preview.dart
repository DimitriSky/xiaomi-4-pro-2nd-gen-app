// Run flutter test tool/clay/preview.dart to refresh the Appearance card.
import 'dart:io';
import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:scooter_key/clay/controls.dart';
import 'package:scooter_key/clay/material.dart';
import 'package:scooter_key/clay/panel.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('Clay theme card', () async {
    final parts = await ClayParts.load();
    final recorder = PictureRecorder();
    final c = Canvas(recorder)..scale(3);
    ClayWall(parts, 0).paint(c, const Size(120, 391 / 3));
    c.save();
    c.translate(10, 10);
    ClayScooter(parts, 0).paint(c, const Size(100, 100 * 380 / 480));
    c.restore();
    c.translate(11, 98);
    c.scale(.28);
    ClaySlot.channel(c, parts, const Size(350, 84), 0);
    button(
      c,
      parts,
      RRect.fromRectXY(const Rect.fromLTWH(6, 6, 72, 72), 36, 36),
      0,
    );
    c.translate(29, 28);
    const ClayLock(0, 0).paint(c, const Size(26, 28));
    final pic = recorder.endRecording();
    final image = await pic.toImage(360, 391);
    final data = await image.toByteData(format: ImageByteFormat.png);
    await File('assets/previews/clay.png')
        .writeAsBytes(data!.buffer.asUint8List());
    image.dispose();
    pic.dispose();
    parts.dispose();
  });
}
