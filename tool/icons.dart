// Run with flutter test tool/icons.dart to regenerate native icons.
import 'dart:io';
import 'dart:convert';
import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:scooter_key/controls/mark.dart';

Future<void> save(String path, int size, void Function(Canvas) draw) async {
  final recorder = PictureRecorder();
  draw(Canvas(recorder));
  final picture = recorder.endRecording();
  final image = await picture.toImage(size, size);
  final png = await image.toByteData(format: ImageByteFormat.png);
  await (await File(path).create(recursive: true))
      .writeAsBytes(png!.buffer.asUint8List());
  image.dispose();
  picture.dispose();
}

void main() {
  test('native app art', () async {
    const res = 'android/app/src/main/res';
    for (final MapEntry(key: name, value: density) in {
      'mdpi': 1.0,
      'hdpi': 1.5,
      'xhdpi': 2.0,
      'xxhdpi': 3.0,
      'xxxhdpi': 4.0,
    }.entries) {
      final square = 48 * density, layer = 108 * density, launch = 96 * density;
      // Android 7 and older: a finished, rounded icon.
      await save('$res/mipmap-$name/ic_launcher.png', square.round(), (c) {
        c.clipRRect(
          RRect.fromRectAndRadius(
            Offset.zero & Size.square(square),
            Radius.circular(square * .23),
          ),
        );
        paintAppIcon(c, square);
      });
      // Adaptive layers. The launcher may crop everything outside 66 of 108 dp.
      await save(
        '$res/mipmap-$name/ic_launcher_background.png',
        layer.round(),
        (c) => paintAppIcon(c, layer, mark: false, scale: .42),
      );
      await save(
        '$res/mipmap-$name/ic_launcher_foreground.png',
        layer.round(),
        (c) => paintAppIcon(c, layer, ground: false, scale: .42),
      );
      await save(
        '$res/drawable-$name/launch_mark.png',
        launch.round(),
        (c) => paintAppIcon(c, launch, ground: false, scale: .8),
      );
    }
    for (final folder in ['AppIcon.appiconset', 'LaunchImage.imageset']) {
      final root = 'ios/Runner/Assets.xcassets/$folder';
      final catalog = jsonDecode(
        await File('$root/Contents.json').readAsString(),
      );
      for (final entry in catalog['images']) {
        final icon = entry['size'] != null;
        final points = double.parse(
          (entry['size'] ?? '80x80').split('x').first,
        );
        final side = points * int.parse(entry['scale'][0]);
        await save(
          '$root/${entry['filename']}',
          side.round(),
          (c) => paintAppIcon(c, side, ground: icon, scale: icon ? .62 : .86),
        );
      }
    }
  });
}
