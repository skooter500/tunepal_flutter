import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:path_parsing/path_parsing.dart';

import '../core/score.dart';

/// Scores are black on white, though the rest of the app is dark.
const paperColor = Color(0xffffffff);
const inkColor = Color(0xff000000);

/// Draws an engraved score, one block below another.
class ScoreView extends StatelessWidget {
  const ScoreView({super.key, required this.score, required this.ink});
  final Score score;
  final Color ink;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      for (final block in score.blocks)
        // Shrinks anything engraved wider than the space there is
        AspectRatioBox(
          block: block,
          child: RepaintBoundary(
            child: CustomPaint(painter: _BlockPainter(block, ink)),
          ),
        ),
    ],
  );
}

class AspectRatioBox extends StatelessWidget {
  const AspectRatioBox({super.key, required this.block, required this.child});
  final ScoreBlock block;
  final Widget child;

  @override
  Widget build(BuildContext context) => ConstrainedBox(
    constraints: BoxConstraints(maxWidth: block.width),
    child: AspectRatio(aspectRatio: block.width / block.height, child: child),
  );
}

class _BlockPainter extends CustomPainter {
  _BlockPainter(this.block, this.ink);
  final ScoreBlock block;
  final Color ink;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / block.width);
    for (final shape in block.shapes) {
      canvas.save();
      final m = shape.transform;
      canvas.transform(
        (Matrix4.identity()
              ..setEntry(0, 0, m[0])
              ..setEntry(1, 0, m[1])
              ..setEntry(0, 1, m[2])
              ..setEntry(1, 1, m[3])
              ..setEntry(0, 3, m[4])
              ..setEntry(1, 3, m[5]))
            .storage,
      );
      final color = shape.color == null ? ink : Color(shape.color!);
      switch (shape) {
        case ScorePath():
          final path = _PathBuilder();
          writeSvgPathDataToPath(shape.data, path);
          canvas.drawPath(
            path.path,
            Paint()
              ..color = color
              ..style = shape.strokeWidth == null ? PaintingStyle.fill : PaintingStyle.stroke
              ..strokeWidth = shape.strokeWidth ?? 0,
          );
        case ScoreText():
          _drawText(canvas, shape, color);
      }
      canvas.restore();
    }
  }

  void _drawText(Canvas canvas, ScoreText shape, Color color) {
    final font = shape.font;
    final painter = TextPainter(
      text: TextSpan(
        text: shape.text,
        style: TextStyle(
          color: color,
          fontSize: font.size,
          fontFamily: font.family == 'music' ? 'abc2svg' : font.family,
          fontFamilyFallback: switch (font.family) {
            'serif' => const ['Times New Roman', 'Georgia', 'Noto Serif', 'DejaVu Serif'],
            'sans-serif' => const ['Helvetica', 'Arial', 'Noto Sans', 'DejaVu Sans'],
            _ => null,
          },
          fontWeight: font.bold ? FontWeight.bold : FontWeight.normal,
          fontStyle: font.italic ? FontStyle.italic : FontStyle.normal,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    final baseline = painter.computeDistanceToActualBaseline(TextBaseline.alphabetic);
    var x = shape.x - painter.width * shape.anchor;
    // abc2svg estimates text widths, so a line can come out too long to fit
    if (shape.text.length > 1 && font.family != 'music' && x + painter.width > block.width) {
      x = math.max(0, block.width - painter.width);
    }
    painter.paint(canvas, Offset(x, shape.y - baseline));
    painter.dispose();
  }

  @override
  bool shouldRepaint(_BlockPainter old) => old.block != block || old.ink != ink;
}

class _PathBuilder extends PathProxy {
  final path = Path();
  @override
  void close() => path.close();
  @override
  void cubicTo(double x1, double y1, double x2, double y2, double x3, double y3) =>
      path.cubicTo(x1, y1, x2, y2, x3, y3);
  @override
  void lineTo(double x, double y) => path.lineTo(x, y);
  @override
  void moveTo(double x, double y) => path.moveTo(x, y);
}
