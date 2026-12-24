// Run with flutter test tool/icons.dart to regenerate native icons.
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:scooter_key/controls/mark.dart';

Future<void> saveImage(
  String path,
  int width,
  int height,
  void Function(Canvas) draw,
) async {
  final recorder = ui.PictureRecorder();
  draw(Canvas(recorder));
  final picture = recorder.endRecording();
  final image = await picture.toImage(width, height);
  final png = await image.toByteData(format: ui.ImageByteFormat.png);
  await (await File(path).create(recursive: true))
      .writeAsBytes(png!.buffer.asUint8List());
  image.dispose();
  picture.dispose();
}

Future<void> save(String path, int size, void Function(Canvas) draw) =>
    saveImage(path, size, size, draw);

String frontMonochromeVector() {
  // Matches paintAppIcon(..., size: 108, scale: .42, front: true) identically
  // to the hand-authored ic_launcher_monochrome.xml for the rear variant.
  const size = 108.0;
  const scale = .42;
  const side = size * scale;
  const s = side / 100.0;
  const tx = (size - side) / 2 + side * .018;
  const ty = (size - side) / 2 + side * .005;
  String x(double v) => (tx + v * s).toStringAsFixed(2);
  String y(double v) => (ty + v * s).toStringAsFixed(2);
  const wheelR = 16 * s;
  final r = wheelR.toStringAsFixed(2);
  final wLeft = (tx + (77 - 16) * s).toStringAsFixed(2);
  final wRight = (tx + (77 + 16) * s).toStringAsFixed(2);
  final wy = y(71);
  const dotR = 9 * s;
  final dr = dotR.toStringAsFixed(2);
  final dDiam = (dotR * 2).toStringAsFixed(2);
  final dLeft = (tx + (11 - 9) * s).toStringAsFixed(2);
  final dy = y(78);
  final stroke = (8.5 * s).toStringAsFixed(2);
  return '<vector xmlns:android="http://schemas.android.com/apk/res/android" '
      'android:width="108dp" android:height="108dp" '
      'android:viewportWidth="108" android:viewportHeight="108">\n'
      '    <path android:strokeColor="#FFFFFFFF" android:strokeWidth="$stroke" '
      'android:strokeLineCap="round" android:strokeLineJoin="round" '
      'android:pathData="M${x(26)},${y(78)}L${x(60)},${y(78)}'
      'M$wLeft,$wy A$r,$r 0,1 0,$wRight,$wy A$r,$r 0,1 0,$wLeft,$wy'
      'M${x(70)},${y(56.6)}L${x(58)},${y(15)}L${x(41)},${y(15)}"/>\n'
      '    <path android:fillColor="#FFFFFFFF" '
      'android:pathData="M$dLeft,$dy'
      'a$dr,$dr 0,1 0,$dDiam 0a$dr,$dr 0,1 0,-$dDiam 0"/>\n'
      '</vector>\n';
}

void _drawAdaptiveCropped(
  Canvas canvas,
  Rect target, {
  required bool front,
  required bool circle,
  Color? monochromeBg,
  Color? monochromeFg,
}) {
  canvas.save();
  if (circle) {
    canvas.clipPath(Path()..addOval(target));
  } else {
    canvas.clipRRect(
      RRect.fromRectAndRadius(target, Radius.circular(target.width * .225)),
    );
  }
  // Android launchers reveal the inner ~66–72 dp of the 108 dp adaptive canvas.
  // Render the full 108 dp canvas scaled so 68 dp maps across [target].
  const visibleDp = 68.0;
  final full = target.width * (108.0 / visibleDp);
  canvas.translate(target.center.dx - full / 2, target.center.dy - full / 2);
  if (monochromeBg != null && monochromeFg != null) {
    canvas.drawRect(
      Offset.zero & Size.square(full),
      Paint()..color = monochromeBg,
    );
    final side = full * .42;
    final dx = front ? side * .018 : side * .005;
    final dy = side * .005;
    canvas.save();
    canvas.translate((full - side) / 2 + dx, (full - side) / 2 + dy);
    KeyLine(
      day: false,
      front: front,
      glow: false,
      ink: monochromeFg,
      dotColor: monochromeFg,
    ).paint(canvas, Size.square(side));
    canvas.restore();
  } else {
    paintAppIcon(canvas, full, scale: .42, front: front);
  }
  canvas.restore();

  final rim = Paint()
    ..style = PaintingStyle.stroke
    ..strokeWidth = 1.2
    ..color = const Color(0x24ffffff);
  if (circle) {
    canvas.drawOval(target, rim);
  } else {
    canvas.drawRRect(
      RRect.fromRectAndRadius(target, Radius.circular(target.width * .225)),
      rim,
    );
  }
}

void _drawSquircleFull(Canvas canvas, Rect target, {required bool front}) {
  final rrect = RRect.fromRectAndRadius(
    target,
    Radius.circular(target.width * .225),
  );
  canvas.save();
  canvas.clipRRect(rrect);
  canvas.translate(target.left, target.top);
  paintAppIcon(canvas, target.width, front: front);
  canvas.restore();
  canvas.drawRRect(
    rrect,
    Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.2
      ..color = const Color(0x24ffffff),
  );
}

void _drawLabel(
  Canvas canvas,
  String text,
  Offset pos, {
  double size = 20,
  FontWeight weight = FontWeight.w600,
  Color color = const Color(0xffedf4f5),
  bool center = false,
}) {
  final tp = TextPainter(
    text: TextSpan(
      text: text,
      style: TextStyle(
        fontFamily: 'Mona Sans',
        fontSize: size,
        fontWeight: weight,
        color: color,
      ),
    ),
    textDirection: TextDirection.ltr,
  )..layout();
  tp.paint(canvas, center ? Offset(pos.dx - tp.width / 2, pos.dy) : pos);
}

Future<void> generateComparisonSheet() async {
  final fontBytes = await File('assets/fonts/MonaSans.ttf').readAsBytes();
  await (FontLoader(
    'Mona Sans',
  )..addFont(Future.value(ByteData.sublistView(fontBytes)))).load();

  const w = 1320, h = 1120;
  await saveImage('design/app-icons/compare.png', w, h, (c) {
    final bg = Offset.zero & Size(w.toDouble(), h.toDouble());
    c.drawRect(
      bg,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xff0d1518), Color(0xff141f24), Color(0xff090e10)],
        ).createShader(bg),
    );

    _drawLabel(
      c,
      'ScooterKey App Icons — Rear vs Front Wheel',
      const Offset(56, 42),
      size: 28,
      weight: FontWeight.w700,
    );
    _drawLabel(
      c,
      'Default (Big rear wheel) on left · Alternate (Big front wheel) on right · Safe zone 66/108 dp verified',
      const Offset(56, 80),
      size: 16,
      weight: FontWeight.w400,
      color: const Color(0xff93a5ab),
    );

    // Column headers: Rear group (left half) and Front group (right half).
    for (final (colIdx, title, front) in [
      (0, 'Big rear wheel (default)', false),
      (1, 'Big front wheel', true),
    ]) {
      final baseX = 56.0 + colIdx * 624.0;
      final panel = RRect.fromRectAndRadius(
        Rect.fromLTWH(baseX, 126, 584, 944),
        const Radius.circular(28),
      );
      c.drawRRect(panel, Paint()..color = const Color(0x55182429));
      c.drawRRect(
        panel,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.2
          ..color = const Color(0x22b9d6df),
      );
      _drawLabel(c, title, Offset(baseX + 28, 152), size: 22);

      // Row 1: Large (220 px) — Rounded square & Circle (adaptive crop).
      _drawLabel(
        c,
        'Large — Rounded square & Adaptive circle',
        Offset(baseX + 28, 198),
        size: 14,
        color: const Color(0xff93a5ab),
      );
      _drawSquircleFull(
        c,
        Rect.fromLTWH(baseX + 42, 230, 220, 220),
        front: front,
      );
      _drawAdaptiveCropped(
        c,
        Rect.fromLTWH(baseX + 312, 230, 220, 220),
        front: front,
        circle: true,
      );

      // Row 2: Phone home-screen sizes (120 px @2x and 64 px @1x) in both shapes.
      _drawLabel(
        c,
        'Phone home-screen scale (120 px & 64 px)',
        Offset(baseX + 28, 486),
        size: 14,
        color: const Color(0xff93a5ab),
      );
      _drawSquircleFull(
        c,
        Rect.fromLTWH(baseX + 42, 522, 120, 120),
        front: front,
      );
      _drawAdaptiveCropped(
        c,
        Rect.fromLTWH(baseX + 190, 522, 120, 120),
        front: front,
        circle: true,
      );
      _drawSquircleFull(
        c,
        Rect.fromLTWH(baseX + 354, 550, 64, 64),
        front: front,
      );
      _drawAdaptiveCropped(
        c,
        Rect.fromLTWH(baseX + 446, 550, 64, 64),
        front: front,
        circle: true,
      );

      // Row 3: Monochrome / Android Themed Icons (dark & light palettes, circle & squircle).
      _drawLabel(
        c,
        'Monochrome (Android themed icons — dark & light, squircle & circle)',
        Offset(baseX + 28, 682),
        size: 14,
        color: const Color(0xff93a5ab),
      );
      _drawAdaptiveCropped(
        c,
        Rect.fromLTWH(baseX + 42, 720, 112, 112),
        front: front,
        circle: false,
        monochromeBg: const Color(0xff1e2a2f),
        monochromeFg: const Color(0xffffb88c),
      );
      _drawAdaptiveCropped(
        c,
        Rect.fromLTWH(baseX + 174, 720, 112, 112),
        front: front,
        circle: true,
        monochromeBg: const Color(0xff1e2a2f),
        monochromeFg: const Color(0xffffb88c),
      );
      _drawAdaptiveCropped(
        c,
        Rect.fromLTWH(baseX + 306, 720, 112, 112),
        front: front,
        circle: false,
        monochromeBg: const Color(0xfff2e4d8),
        monochromeFg: const Color(0xff6b2c0e),
      );
      _drawAdaptiveCropped(
        c,
        Rect.fromLTWH(baseX + 438, 720, 112, 112),
        front: front,
        circle: true,
        monochromeBg: const Color(0xfff2e4d8),
        monochromeFg: const Color(0xff6b2c0e),
      );

      // Row 4: Full 108 dp adaptive layer with 66 dp safe-zone ring overlay.
      _drawLabel(
        c,
        '108 dp adaptive layer with 66 dp safe-zone circle',
        Offset(baseX + 28, 864),
        size: 14,
        color: const Color(0xff93a5ab),
      );
      final specRect = Rect.fromLTWH(baseX + 42, 896, 150, 150);
      c.save();
      c.clipRRect(RRect.fromRectAndRadius(specRect, const Radius.circular(16)));
      c.translate(specRect.left, specRect.top);
      paintAppIcon(c, specRect.width, scale: .42, front: front);
      c.restore();
      c.drawCircle(
        specRect.center,
        specRect.width * (33.0 / 108.0),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.5
          ..color = const Color(0xaa7fc0d6),
      );
    }
  });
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
      for (final (suffix, front) in [('', false), ('_front', true)]) {
        // Android 7 and older: a finished, rounded icon.
        await save('$res/mipmap-$name/ic_launcher$suffix.png', square.round(), (
          c,
        ) {
          c.clipRRect(
            RRect.fromRectAndRadius(
              Offset.zero & Size.square(square),
              Radius.circular(square * .23),
            ),
          );
          paintAppIcon(c, square, front: front);
        });
        // Adaptive layers. The launcher may crop everything outside 66 of 108 dp.
        await save(
          '$res/mipmap-$name/ic_launcher${suffix}_background.png',
          layer.round(),
          (c) => paintAppIcon(c, layer, mark: false, scale: .42, front: front),
        );
        await save(
          '$res/mipmap-$name/ic_launcher${suffix}_foreground.png',
          layer.round(),
          (c) =>
              paintAppIcon(c, layer, ground: false, scale: .42, front: front),
        );
      }
      await save(
        '$res/drawable-$name/launch_mark.png',
        launch.round(),
        (c) => paintAppIcon(c, launch, ground: false, scale: .8),
      );
    }
    await File('$res/drawable/ic_launcher_front_monochrome.xml')
        .writeAsString(frontMonochromeVector());

    for (final (folder, front) in [
      ('AppIcon.appiconset', false),
      ('AppIconFront.appiconset', true),
      ('LaunchImage.imageset', false),
    ]) {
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
          (c) => paintAppIcon(
            c,
            side,
            ground: icon,
            scale: icon ? .62 : .86,
            front: front,
          ),
        );
      }
    }

    await generateComparisonSheet();
  });
}
