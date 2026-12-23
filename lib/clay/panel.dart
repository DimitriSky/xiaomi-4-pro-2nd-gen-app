import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../art.dart' show odometerDigits;
import '../controls/look.dart' show Bolt;
import '../scooter.dart';
import 'material.dart';

/// Lay out in the proportions of the mould. Extra height on tall phones is
/// divided between the scooter and the clearances above and below it.
class ClayPanel extends StatelessWidget {
  const ClayPanel(this.d, {required this.landscape, super.key});
  final bool landscape;
  final Dashboard d;
  @override
  Widget build(BuildContext context) {
    final t = ClayTone.of(context);
    final parts = ClayParts.of(context);
    final locked = d.data?.locked;
    final title = locked == null
        ? (d.busy ? 'Connecting' : 'Unknown')
        : locked
        ? 'Locked'
        : 'Unlocked';
    final checked = d.updated == null
        ? null
        : TimeOfDay.fromDateTime(d.updated!).format(context);
    final detail =
        d.progress ??
        (d.demo
            ? 'Simulated motor'
            : locked == null
            ? 'Tap Reconnect'
            : checked == null
            ? ''
            : 'Checked $checked');
    final range = d.range?.toStringAsFixed(1);
    final total = d.data?.total;
    return LayoutBuilder(
      builder: (context, box) {
        // On a rotated phone the latch still owns the bottom of the screen.
        // Move the scooter alongside the complete column of readings.
        final side = landscape ? 436.0 : 0.0;
        final width = 604.0 + side;
        final height = landscape
            ? 334.0
            : (box.maxHeight * width / box.maxWidth).clamp(645.0, 1030.0);
        final extra = landscape ? 0.0 : height - 700;
        final titleOffset = math.max(0.0, extra * .19);
        final wheels = landscape ? 319.0 : height - 184 - extra * .31;
        // The timestamp must clear the grips even with the battery slab,
        // an alert and a large system font on a compact display.
        final model = landscape
            ? 390.0
            : math.min(540.0, (wheels - titleOffset - 150) * 480 / 380);
        Widget line(
          String text,
          double top,
          double h,
          double font, {
          double weight = 700,
        }) => Positioned(
          left: side + 26,
          right: 26,
          top: top,
          height: h,
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              text,
              maxLines: 1,
              style: rounded(font, ink(t), weight: weight).copyWith(
                letterSpacing: font * .009,
                shadows: [
                  Shadow(
                    color: Color.lerp(ink(t), Colors.black, .6)!,
                    offset: Offset(0, font * .014),
                    blurRadius: .6,
                  ),
                  Shadow(
                    color: Colors.white54,
                    offset: Offset(0, -font * .013),
                    blurRadius: 1,
                  ),
                ],
                foreground: Paint()
                  ..shader = LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [
                      Color.lerp(ink(t), Colors.white, .11)!,
                      ink(t),
                      Color.lerp(ink(t), Colors.black, .18)!,
                    ],
                  ).createShader(Rect.fromLTWH(0, 0, 1, font)),
              ),
            ),
          ),
        );
        return FittedBox(
          child: SizedBox(
            width: width,
            height: height,
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                line(title, titleOffset, 105, 99),
                line(detail, 100 + titleOffset, 37, 31, weight: 590),
                Positioned(
                  left: ((landscape ? side : width) - model) / 2,
                  bottom: height - wheels,
                  width: model,
                  height: model * 380 / 480,
                  child: CustomPaint(painter: ClayScooter(parts, t)),
                ),
                Positioned(
                  left: side + 40,
                  right: 40,
                  top: landscape ? 145 : wheels + 2 + extra * .085,
                  height: 116,
                  child: TweenAnimationBuilder<double>(
                    key: ValueKey(range),
                    duration: Duration(
                      milliseconds: MediaQuery.disableAnimationsOf(context)
                          ? 0
                          : 320,
                    ),
                    curve: Curves.easeOutBack,
                    tween: Tween(begin: .86, end: 1),
                    builder: (_, scale, child) =>
                        Transform.scale(scale: scale, child: child),
                    child: CustomPaint(painter: _Distance(parts, t, range)),
                  ),
                ),
                Positioned(
                  left: side + 29,
                  right: 29,
                  bottom: 8 + extra * .09,
                  height: 48,
                  child: _Readings(
                    d.data?.battery,
                    d.stats.charging == true,
                    total,
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class ClayScooter extends CustomPainter {
  const ClayScooter(this.parts, this.t);
  final ClayParts parts;
  final double t;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.width / 480);
    void oval(
      double x,
      double y,
      double w,
      double h,
      double opacity,
      double blur,
    ) {
      canvas.drawOval(
        Rect.fromCenter(center: Offset(x, y), width: w, height: h),
        Paint()
          ..color = mix(0xff2e1c16, 0xff6f340a, t).withValues(alpha: opacity)
          ..maskFilter = MaskFilter.blur(BlurStyle.normal, blur),
      );
    }

    oval(235, 361, 506, 16, .27, 9);
    oval(235, 361, 397, 8, .55, 3);
    oval(71, 365, 96, 9, .53, 3);
    oval(424, 369, 94, 9, .6, 3);
    void model(String key, double alpha) {
      final image = parts.images[key]!;
      canvas.drawImageRect(
        image,
        Rect.fromLTWH(0, 0, image.width.toDouble(), image.height.toDouble()),
        const Rect.fromLTWH(0, 0, 480, 380),
        Paint()
          ..filterQuality = FilterQuality.medium
          ..color = Colors.white.withValues(alpha: alpha),
      );
    }

    if (t < 1) model('iris', 1);
    if (t > 0) model('poppy', t);
    canvas.restore();
  }

  @override
  bool shouldRepaint(ClayScooter old) => old.t != t || old.parts != parts;
}

/// Atlas cells all share one baseline. Tint the neutral relief while keeping
/// the mottling and highlights, then cast one shadow from the assembled row.
class _Distance extends CustomPainter {
  const _Distance(this.parts, this.t, this.km);
  final ClayParts parts;
  final double t;
  final String? km;
  @override
  void paint(Canvas c, Size size) {
    final atlas = parts.images['figures']!;
    final figures = [
      for (final n in (km ?? '-').split(''))
        switch (n) {
          '.' => 10,
          '-' => 13,
          _ => int.parse(n),
        },
      11,
      12,
    ];
    const widths = [
      91.0,
      62.0,
      89.0,
      88.0,
      91.0,
      89.0,
      90.0,
      89.0,
      88.0,
      90.0,
      39.0,
      47.0,
      75.0,
      76.0,
    ];
    final width = figures.fold(0.0, (sum, n) => sum + widths[n]) + 12;
    final s = math.min(size.height / 116, size.width / width);
    c.save();
    c.translate((size.width - width * s) / 2, (size.height - 116 * s) / 2);
    c.scale(s);
    void row(Paint paint) {
      var x = 0.0;
      for (final n in figures) {
        if (n == 11) x += 12;
        final center = x + widths[n] / 2;
        final offset = n == 1
            ? 4.5
            : n == 11
            ? -1.0
            : 0.0;
        c.drawImageRect(
          atlas,
          Rect.fromLTWH(n * 300.0, 0, 300, 348),
          Rect.fromLTWH(center - 50 - offset, 0, 100, 116),
          paint,
        );
        x += widths[n];
      }
    }

    final bounds = Rect.fromLTWH(-20, -20, width + 40, 162);
    c.save();
    c.translate(0, 7);
    c.saveLayer(
      bounds,
      Paint()
        ..imageFilter = ui.ImageFilter.blur(sigmaX: 5, sigmaY: 5)
        ..colorFilter = ColorFilter.mode(
          shade(t).withValues(alpha: .60),
          BlendMode.srcIn,
        ),
    );
    row(Paint());
    c.restore();
    c.restore();
    final color = pigment(t);
    row(
      Paint()
        ..filterQuality = FilterQuality.medium
        ..colorFilter = ColorFilter.matrix([
          .53 + t * .52,
          0,
          0,
          0,
          color.r * 255 - 136 * (.53 + t * .52),
          0,
          .51,
          0,
          0,
          color.g * 255 - 136 * .51,
          0,
          0,
          .73 - t * .24,
          0,
          color.b * 255 - 136 * (.73 - t * .24),
          0,
          0,
          0,
          1,
          0,
        ]),
    );
    c.restore();
  }

  @override
  bool shouldRepaint(_Distance old) =>
      old.t != t || old.parts != parts || old.km != km;
}

class _Readings extends StatelessWidget {
  const _Readings(this.percent, this.charging, this.total);
  final int? percent;
  final bool charging;
  final double? total;
  @override
  Widget build(BuildContext context) {
    final t = ClayTone.of(context);
    final parts = ClayParts.of(context);
    final digits = total == null ? '—' : odometerDigits(total!);
    return Row(
      children: [
        SizedBox(
          width: charging ? 104 : 78,
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Row(
              children: [
                if (charging)
                  CustomPaint(size: const Size(21, 33), painter: Bolt(ink(t))),
                Text(
                  '${percent ?? '—'}%',
                  style: rounded(39, ink(t), weight: 640),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: TweenAnimationBuilder<double>(
            tween: Tween(end: (percent ?? 0) / 10),
            duration: Duration(
              milliseconds: MediaQuery.disableAnimationsOf(context) ? 0 : 390,
            ),
            builder: (_, level, _) => CustomPaint(
              size: const Size(double.infinity, 34),
              painter: _Pellets(parts, t, level),
            ),
          ),
        ),
        const SizedBox(width: 28),
        SizedBox(
          width: 153,
          child: FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerRight,
            child: Row(
              children: [
                for (final n in digits.split(''))
                  CustomPaint(
                    painter: _Tile(parts, t),
                    child: SizedBox(
                      width: 37,
                      height: 41,
                      child: Center(
                        child: Text(
                          n,
                          textScaler: TextScaler.noScaling,
                          style: rounded(34, ink(t), weight: 650),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _Pellets extends CustomPainter {
  const _Pellets(this.parts, this.t, this.level);
  final ClayParts parts;
  final double t, level;

  @override
  void paint(Canvas canvas, Size size) {
    final cell = size.width / 10;
    final r = cell * .44;
    for (var i = 0; i < 10; i++) {
      final center = Offset(cell * (i + .5), size.height / 2);
      final rect = Rect.fromCircle(center: center, radius: r);
      final circle = RRect.fromRectXY(rect, r, r);
      final fraction = (level - i).clamp(0.0, 1.0);
      if (fraction == 0) {
        groove(canvas, circle, t, depth: 1.15);
        continue;
      }
      shadow(canvas, circle, shade(t).withValues(alpha: .46), 5, 4);
      void roll(Color color) {
        canvas.drawCircle(
          center,
          r,
          Paint()
            ..shader = RadialGradient(
              center: const Alignment(-.22, -.55),
              radius: .82,
              colors: [
                Color.lerp(color, Colors.white, .23)!,
                color,
                Color.lerp(color, Colors.black, .5)!,
              ],
              stops: const [0, .42, 1],
            ).createShader(rect),
        );
      }

      canvas.save();
      if (fraction < 1) {
        roll(const Color(0xffffedd8));
        canvas.clipRect(
          Rect.fromLTWH(
            rect.left,
            rect.top,
            rect.width * fraction,
            rect.height,
          ),
        );
      }
      roll(mix(0xff8485bb, 0xffdf4532, t));
      canvas.restore();
      parts.texture(canvas, circle, .5);
    }
  }

  @override
  bool shouldRepaint(_Pellets old) =>
      old.level != level || old.t != t || old.parts != parts;
}

class _Tile extends CustomPainter {
  const _Tile(this.parts, this.t);
  final ClayParts parts;
  final double t;
  @override
  void paint(Canvas c, Size size) => button(
    c,
    parts,
    RRect.fromRectXY((Offset.zero & size).deflate(.6), 7, 7),
    t,
    depth: .61,
  );
  @override
  bool shouldRepaint(_Tile old) => old.t != t || old.parts != parts;
}
