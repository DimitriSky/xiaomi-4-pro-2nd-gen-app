// Run flutter test tool/pocket/preview.dart to refresh the Appearance card.
import 'dart:io';
import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:scooter_key/pocket/controls.dart';
import 'package:scooter_key/pocket/display.dart';
import 'package:scooter_key/pocket/sprite.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('Pocket theme card', () async {
    final parts = await PocketParts.load();
    final recorder = PictureRecorder();
    final c = Canvas(recorder);
    c.drawColor(lcd, BlendMode.src);
    parts.draw(
      c,
      const Rect.fromLTWH(40, 17, 280, 280 * PocketParts.heightRatio),
    );
    c.save();
    c.translate(36, 310);
    c.scale(.8);
    PocketTrack.channel(c, const Size(360, 84));
    stamp(
      c,
      capsule(const Rect.fromLTWH(9.35, 9.35, 65.3, 65.3), 32.65, 2.5),
      lcd,
    );
    drawLock(c, const Rect.fromLTWH(29, 26, 26, 32), ink, 0);
    PocketTrack.arrows(c, const Offset(89, 42));
    c.restore();
    DotGrid(parts.grid).paint(c, const Size(360, 391));
    final pic = recorder.endRecording();
    final image = await pic.toImage(360, 391);
    final data = await image.toByteData(format: ImageByteFormat.png);
    await File('assets/previews/pocket.png')
        .writeAsBytes(data!.buffer.asUint8List());
    image.dispose();
    pic.dispose();
    parts.dispose();
  });
}
