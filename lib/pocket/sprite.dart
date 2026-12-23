import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../appearance.dart';
import '../controls/skin.dart';
import 'display.dart';

/// Draw once at LCD resolution. The alpha channel is the one-bit mask, so
/// every scale uses the same dots and the same dither, even on a tablet.
class PocketParts extends ThemeAssets {
  static const heightRatio = _Sprite.height / _Sprite.width;
  final ui.FragmentProgram grid;
  PocketParts._(ui.Image scooter, this.grid) : super({'scooter': scooter});
  static PocketParts of(BuildContext context) => context.assets! as PocketParts;

  static Future<PocketParts> load() async {
    final grid = await ui.FragmentProgram.fromAsset('shaders/pocket.frag');
    final recorder = ui.PictureRecorder();
    _Sprite().draw(Canvas(recorder));
    final picture = recorder.endRecording();
    try {
      return PocketParts._(
        await picture.toImage(_Sprite.width, _Sprite.height),
        grid,
      );
    } finally {
      picture.dispose();
    }
  }

  void draw(Canvas canvas, Rect bounds) {
    final image = images['scooter']!;
    final source = Rect.fromLTWH(
      0,
      0,
      image.width.toDouble(),
      image.height.toDouble(),
    );
    final paint = Paint()..filterQuality = FilterQuality.none;
    canvas.drawImageRect(
      image,
      source,
      bounds.shift(Offset(bounds.width / 410, bounds.width / 345)),
      paint..colorFilter = const ColorFilter.mode(echo, BlendMode.srcIn),
    );
    canvas.drawImageRect(image, source, bounds, paint..colorFilter = null);
  }
}

class PocketScooter extends CustomPainter {
  const PocketScooter(this.parts);
  final PocketParts parts;
  @override
  void paint(Canvas canvas, Size size) =>
      parts.draw(canvas, Offset.zero & size);
  @override
  bool shouldRepaint(PocketScooter old) => old.parts != parts;
}

/// Draw parts from back to front on one integer lattice. Clear pixels cut
/// through parts behind them, so even the highlights show the LCD texture.
class _Sprite {
  static const width = 204, height = 195;
  final dots = Uint8List(width * height);

  void pixel(int x, int y, [bool on = true]) {
    assert(x >= 0 && x < width && y >= 0 && y < height);
    dots[y * width + x] = on ? 1 : 0;
  }

  void bar(int x, int y, int length, [bool on = true]) {
    final i = y * width + x;
    dots.fillRange(i, i + length, on ? 1 : 0);
  }

  // Spaces leave the layer below intact, periods punch out a highlight.
  void detail(int x, int y, List<String> rows) {
    for (final row in rows) {
      for (var i = 0; i < row.length; i++) {
        if (row[i] != ' ') pixel(x + i, y, row[i] == '#');
      }
      y++;
    }
  }

  void draw(Canvas canvas) {
    ground();
    wheel(27, front: false);
    wheel(175, front: true);
    mudguards();
    deck();
    fork();
    column();
    cockpit();

    final paint = Paint()
      ..isAntiAlias = false
      ..color = ink;
    for (var y = 0; y < height; y++) {
      var x = 0;
      while (x < width) {
        final start = x;
        while (x < width && dots[y * width + x] != 0) {
          x++;
        }
        if (x != start) {
          canvas.drawRect(
            Rect.fromLTRB(
              start.toDouble(),
              y.toDouble(),
              x.toDouble(),
              y + 1.0,
            ),
            paint,
          );
        }
        x++;
      }
    }
  }

  void ground() {
    // Offset the stipple on alternate rows. A broken baseline under each
    // tyre ties it to the floor without drawing a continuous outline.
    for (var i = 0; i < 7; i++) {
      final margin = [9, 5, 0, 3, 5, 14, 21][i];
      for (var x = margin; x < width - margin; x++) {
        final contact = (x - 27).abs() < 16 || (x - 175).abs() < 16;
        final mark = switch (i) {
          0 => x % 3 == 0 && x % 10 != 0,
          1 => x % 3 == 2 && x % 11 != 1,
          2 => x % 3 == 0,
          3 => x % 3 == 2 && x % 9 != 5,
          4 => x % 3 == 1 && x % 8 != 1,
          5 => false,
          _ => x % 4 == 1,
        };
        if (mark || (contact && i < 4 && (x + i).isOdd)) pixel(x, 188 + i);
      }
    }
  }

  void wheel(int cx, {required bool front}) {
    // Stepped tyre, knurled shoulder, polished lip, rim, recessed hub.
    // Keep a continuous highlight between the rim and the tread.
    for (var y = -22; y <= 22; y++) {
      for (var x = -22; x <= 22; x++) {
        final r = math.sqrt(x * x + y * y);
        if (r > 22.5) continue;
        final check = (x + y).isEven;
        final light = y + x ~/ 2 < 2;
        final on = switch (r) {
          > 21.0 => true,
          > 18.2 => check || (!light && x.isEven && y % 3 == 0),
          > 16.2 => true,
          > 15.4 => !light && check,
          > 13.3 => false,
          > 12.4 => check || (!light && x % 4 == 1),
          > 10.2 => true,
          > 9.0 => check && x % 3 != 0,
          > 6.5 => false,
          > 5.3 => front ? check : true,
          > 2.3 => true,
          _ => false,
        };
        pixel(cx + x, 168 + y, on);
      }
    }
    // Bolt circle on the hub motor.
    if (front) {
      for (final d in [-8, 8]) {
        pixel(cx + d, 168);
        pixel(cx, 168 + d);
      }
    }
  }

  void mudguards() {
    // Rear stays and the short, ribbed cap above the front tyre.
    for (var y = 142; y < 160; y++) {
      final x = 42 + (y - 142) ~/ 4;
      bar(x, y, 5);
      if (y.isEven) pixel(x + 2, y, false);
    }
    // dart format off
    const rear = [
      0,0,0,0,0,0,0,0,1,1,1,1,2,2,2,3,3,4,4,5,6,7,8,9,10,11,12,13,
    ];
    // dart format on
    for (var x = 0; x < 50; x++) {
      final d = (x - 27).abs();
      final y = 132 + rear[d];
      final h = d > 21 ? 8 : 11;
      for (var i = 0; i < h; i++) {
        pixel(
          x,
          y + i,
          x < 2 ||
              x > 47 ||
              i < 2 ||
              i >= h - 4 ||
              (i == h - 5 && x.isEven) ||
              (i == h - 6 && x % 4 == 1) ||
              (x > 37 && (x + i).isOdd),
        );
      }
    }
    detail(0, 146, ['##..###', '#..#.##', '##..###', '#######', ' ######']);
    // dart format off
    const front = [
      0,0,0,0,0,0,0,0,0,0,1,1,1,2,2,2,3,3,4,5,6,7,8,9,
    ];
    // dart format on
    for (var x = 166; x <= 198; x++) {
      final y = 137 + front[(x - 175).abs()];
      final h = x > 192 ? 7 : 8;
      for (var i = 0; i < h; i++) {
        pixel(
          x,
          y + i,
          i < 2 ||
              i > h - 4 ||
              x >= 197 ||
              (i == h - 5 && x.isEven) ||
              (x > 189 && i == 3 && x.isOdd),
        );
      }
    }
  }

  void deck() {
    // Swingarm and its axle cap. The flat top flows up into the folding
    // joint. Two staggered rows of perforations run along the lower rail.
    for (var y = 160; y <= 170; y++) {
      bar(27, y, 26, y < 162 || y > 168 || y == 165);
      if (y == 167) {
        for (var x = 30; x < 52; x += 3) {
          pixel(x, y);
        }
      }
    }
    detail(24, 164, [
      ' ##### ',
      '#######',
      '##...##',
      '#.....#',
      '#..#..#',
      '#.....#',
      '##...##',
      '#######',
      ' ##### ',
    ]);
    // dart format off
    const rise = [
      0,0,0,0,1,1,2,3,4,5,6,7,9,10,12,13,15,16,18,20,22,24,26,28,30,
    ];
    const base = [
      0,0,1,1,1,2,2,3,4,5,6,7,8,9,10,11,13,14,16,17,19,20,22,24,25,27,29,31,33,35,37,39,
    ];
    // dart format on
    for (var x = 44; x <= 163; x++) {
      final top =
          156 +
          math.max<int>(0, 52 - x) -
          rise[(x - 132).clamp(0, rise.length - 1)];
      final bottom =
          173 - math.max<int>(0, 46 - x) - base[math.max(0, x - 132)];
      final line = x < 52 ? 163 : top + ((bottom - top) * .4).round();
      for (int y = top; y <= bottom; y++) {
        final a = y - top, b = bottom - y;
        final dark =
            a < 2 ||
            b < 2 ||
            y == line ||
            y == line + 1 ||
            (a == 2 && x.isEven && x > 50) ||
            (a == 3 && x.isOdd && x > 50) ||
            (y > line + 1 &&
                (x > 135
                    ? (x + y).isEven
                    : switch (b) {
                        2 || 6 => x % 3 == 0,
                        3 => x % 3 == 2,
                        5 => x % 3 == 1,
                        _ => false,
                      }));
        pixel(x, y, dark);
      }
    }
  }

  void fork() {
    for (var y = 136; y <= 168; y++) {
      final x = 160 + (y - 136) ~/ 3;
      for (var i = 0; i < 10; i++) {
        pixel(x + i, y, i < 2 || i >= 8 || (i < 5 && (x + i + y).isEven));
      }
    }
    detail(170, 164, [
      '##..#...###',
      '###.....###',
      '####...####',
      '####...####',
      '###..#..###',
      '###.....###',
      '###.....###',
      ' ######### ',
      '  #######  ',
    ]);
  }

  void column() {
    for (var y = 12; y < 127; y++) {
      final x = 131 + (y - 12) ~/ 5;
      for (var i = 0; i < 12; i++) {
        pixel(x + i, y, i < 2 || i >= 10 || (i >= 6 && (x + y + i).isEven));
      }
    }
    // The left edge of the collar continues the rise of the deck. Keep
    // both sides of the hinge continuous up to the lower headset bearing.
    for (var i = 0; i < 7; i++) {
      bar(151 - i ~/ 4, 132 + i, 6, false);
      bar(151 - i ~/ 4, 132 + i, 2);
    }
    detail(151, 122, [
      '  ############# ',
      '  ############# ',
      '   #........### ',
      '   ##....#...## ',
      '   ##.........##',
      '  ####..####..##',
      ' #######....##.#',
      '###..##......###',
      '##...##..##..###',
      '##...##...#..## ',
      '  ...##......###',
      '  ...###....####',
      '  ...########..##',
      ' ....########...##',
      ' ....######.#....##',
      ' ...#####..##....##',
    ]);
  }

  void cockpit() {
    // Rubber grips with a bright top edge, brake blade and display housing.
    detail(112, 3, [
      '  #########################################  ',
      ' ########################################### ',
      '##.........................................##',
      '#..##...#..#..#..#..#..#..#..#..#..#..#..#.##',
      '#.#..#..#..#..#..#..#..#..#..#..#..#..#..#.##',
      '#..##..#..#..#..#..#..#..#..#..#..#..#..#..##',
      '##...####.##.##.##.##.##.##.##.##.##.##.#####',
      ' ########################################### ',
      '  #########################################  ',
      '   ###################################       ',
    ]);
    detail(146, 10, [
      '     ######         ',
      '     ##########     ',
      '  #####.......###   ',
      '  #########.....####',
      '      ########...###',
      '          ##########',
      '             ###### ',
    ]);
    detail(129, 0, [
      '  ###########    ',
      ' ##############  ',
      '##........#...## ',
      '#...##..........#',
      '####...####....##',
      '  ##..##..##....#',
      '  ##..#....##...#',
      '  ##..#...###...#',
      '  ##..##..#....##',
      '  ###..###...#.##',
      '  ###.......##.##',
      '  #####.......## ',
      '  ######..#####  ',
      '   ###########   ',
      '    ###     ##   ',
    ]);
    // Bell, chrome rim, striker and the clamp behind it.
    detail(137, 25, [
      '   #######  ',
      '  ######### ',
      ' ##.......##',
      ' ##...###..#',
      ' ##..##..#.#',
      '###..#...#.#',
      ' ##..##.#..#',
      ' ##...##..##',
      '  ######### ',
      '  ########  ',
      '   ######   ',
      '   ####     ',
    ]);
  }
}
