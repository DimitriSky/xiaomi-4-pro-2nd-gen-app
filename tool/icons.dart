// Run with flutter test tool/icons.dart to regenerate native icons.
import 'dart:io';
import 'dart:convert';
import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:scooter_key/art.dart';

Future<void> save(String path, int size, {bool ios = false}) async {
  final recorder = PictureRecorder();
  final canvas = Canvas(recorder);
  if (ios) canvas.drawColor(lime, BlendMode.src);
  const Emblem().paint(canvas, Size.square(size.toDouble()));
  final picture = recorder.endRecording();
  final image = await picture.toImage(size, size);
  final png = await image.toByteData(format: ImageByteFormat.png);
  await File(path).writeAsBytes(png!.buffer.asUint8List());
  image.dispose();
  picture.dispose();
}

void main() {
  test('native app art', () async {
    for (final entry in {
      'mdpi': 48,
      'hdpi': 72,
      'xhdpi': 96,
      'xxhdpi': 144,
      'xxxhdpi': 192,
    }.entries) {
      await save(
        'android/app/src/main/res/mipmap-${entry.key}/ic_launcher.png',
        entry.value,
      );
    }
    for (final folder in ['AppIcon.appiconset', 'LaunchImage.imageset']) {
      final root = 'ios/Runner/Assets.xcassets/$folder';
      final catalog = jsonDecode(
        await File('$root/Contents.json').readAsString(),
      );
      for (final entry in catalog['images']) {
        final side = double.parse((entry['size'] ?? '80x80').split('x').first);
        final scale = int.parse(entry['scale'][0]);
        await save(
          '$root/${entry['filename']}',
          (side * scale).round(),
          ios: entry['size'] != null,
        );
      }
    }
  });
}
