// Run with flutter test tool/instrument/preview.dart to draw the theme card.
import 'dart:io';
import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:scooter_key/instrument/parts.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('Instrument theme card', () async {
    final parts = await Machined.load();
    const width = 120.0, height = width / .92;
    final recorder = PictureRecorder();
    final canvas = Canvas(recorder)..scale(3);
    SteelPlate(parts).paint(canvas, const Size(width, height));
    const scooter = width * .76;
    final tall = scooter / SteelScooter.size.aspectRatio;
    parts.draw(
      canvas,
      'scooter',
      Rect.fromLTWH(width * .12, height * .735 - tall, scooter, tall),
    );
    const slot = Rect.fromLTWH(
      width * .10,
      height * .77,
      width * .80,
      height * .155,
    );
    parts.strip(canvas, 'slot84on', slot);
    final knob = slot.height * .84;
    parts.draw(
      canvas,
      'knob',
      Rect.fromCenter(
        center: Offset(slot.right - slot.height / 2, slot.center.dy),
        width: knob,
        height: knob,
      ),
    );
    final picture = recorder.endRecording();
    final image = await picture.toImage(360, 391);
    final png = await image.toByteData(format: ImageByteFormat.png);
    await File('assets/previews/instrument.png')
        .writeAsBytes(png!.buffer.asUint8List());
    image.dispose();
    picture.dispose();
    parts.dispose();
  });
}
