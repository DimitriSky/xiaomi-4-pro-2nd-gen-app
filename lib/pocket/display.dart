import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

const ink = Color(0xff021710);
const lcd = Color(0xffd6efce);
const echo = Color(0x1b183825);

TextStyle pixels(double size, [Color color = ink]) =>
    TextStyle(fontFamily: 'Pocket', fontSize: size, height: 1, color: color);

/// The electrode pattern stays in screen coordinates as content moves.
class DotGrid extends CustomPainter {
  const DotGrid(this.program);
  final ui.FragmentProgram program;
  @override
  void paint(Canvas c, Size size) {
    final dots = program.fragmentShader()..setFloat(0, 2.5);
    c.drawRect(Offset.zero & size, Paint()..shader = dots);
    dots.dispose();
  }

  @override
  bool shouldRepaint(DotGrid old) => old.program != program;
  @override
  bool? hitTest(Offset position) => false;
}

void block(Canvas c, Rect rect, [Color color = ink]) {
  c.drawRect(
    rect,
    Paint()
      ..isAntiAlias = false
      ..color = color,
  );
}

/// Round ends stepped on the pixel lattice. A single path keeps adjacent
/// rows joined when the display scale isn't an integer multiple of a dot.
Path capsule(Rect r, double radius, double dot) {
  final rad = math.min(radius, r.shortestSide / 2);
  final steps = math.max(1, (rad / dot).round());
  final scale = rad / steps;
  return stepped(r, scale, [
    for (int i = 0; i < steps; i++)
      (steps - math.sqrt(steps * steps - math.pow(steps - i - .44, 2))).round(),
  ]);
}

/// Insets are measured in dots from the left edge. Mirror the same rows at
/// all four corners, keeping the top and bottom aligned at fractional scales.
Path stepped(Rect r, double dot, List<num> insets) {
  final path = Path()..fillType = PathFillType.nonZero;
  for (final (i, inset) in insets.indexed) {
    final x = dot * inset;
    for (final y in [r.top + dot * i, r.bottom - dot * (i + 1)]) {
      path.addRect(Rect.fromLTRB(r.left + x, y, r.right - x, y + dot));
    }
  }
  final end = dot * insets.length;
  if (r.height > 2 * end) {
    path.addRect(Rect.fromLTRB(r.left, r.top + end, r.right, r.bottom - end));
  }
  return path;
}

void stamp(Canvas c, Path path, Color color, {double depth = 0}) {
  final paint = Paint()..isAntiAlias = false;
  if (depth > 0) {
    c.drawPath(path.shift(Offset(depth * .65, depth)), paint..color = echo);
  }
  c.drawPath(path, paint..color = color);
}

/// Bit rows, high bit on the left. Used for pictograms and the large digits.
void bitmap(
  Canvas c,
  Rect rect,
  int width,
  List<int> rows, [
  Color color = ink,
]) {
  final path = Path();
  for (int y = 0; y < rows.length; y++) {
    final row = rows[y];
    for (int x = 0; x < width; x++) {
      if (row & (1 << (width - x - 1)) == 0) continue;
      path.addRect(Rect.fromLTWH(x.toDouble(), y.toDouble(), 1, 1));
    }
  }
  c.save();
  c.translate(rect.left, rect.top);
  c.scale(rect.width / width, rect.height / rows.length);
  stamp(c, path, color);
  c.restore();
}

void drawLock(Canvas c, Rect bounds, Color color, double open) {
  c.save();
  c.translate(bounds.left, bounds.top);
  c.scale(bounds.width / 16, bounds.height / 20);
  // The shackle swings out in discrete increments, pivoting on the post.
  final shift = (open * 7).roundToDouble();
  // dart format off
  bitmap(c, Rect.fromLTWH(2 + shift, 0, 12, 9), 12, [
    0x0f0,0x3fc,0x70e,0xe07,0xe07,0xe07,
    for (var i = 0; i < 3; i++) shift > 3 ? 0xe00 : 0xe07,
  ], color);
  bitmap(c, const Rect.fromLTWH(0, 8, 16, 12), 16, const [
    0x3ffc,0x7ffe,0xffff,0xffff,0xfe7f,0xfc3f,
    0xfc3f,0xfe7f,0xfe7f,0xffff,0x7ffe,0x3ffc,
  ], color);
  // dart format on
  c.restore();
}
