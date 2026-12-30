import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_parsing/path_parsing.dart';

import '../core/score.dart';

/// Scores are black on white, though the rest of the app is dark.
const paperColor = Color(0xffffffff);
const inkColor = Color(0xff000000);
const _playingColor = Color(0x99b0d20d);

/// Engraves a tune to fit the width there is, and follows along as it plays.
class ScoreSheet extends StatefulWidget {
  const ScoreSheet({
    super.key,
    required this.engraver,
    required this.notation,
    required this.through,
    required this.onError,
    this.onScore,
  });
  final ScoreEngraver engraver;
  final String notation;

  /// How far through the tune playing is, up to 1, or null when it hasn't started.
  final ValueListenable<double?> through;

  /// What to show when the tune can't be drawn.
  final WidgetBuilder onError;
  final ValueChanged<Score>? onScore;

  @override
  State<ScoreSheet> createState() => _ScoreSheetState();
}

class _ScoreSheetState extends State<ScoreSheet> {
  Score? _score;
  var _failed = false;
  double? _width;

  final _scroll = ScrollController(keepScrollOffset: false);
  final _playing = ValueNotifier(const <int>{});
  List<GlobalKey> _blocks = const [];
  int? _block;
  // Runs for a while after the player scrolls, to leave the score where they put it
  Timer? _leaveBe;

  @override
  void initState() {
    super.initState();
    widget.through.addListener(_follow);
  }

  @override
  void didUpdateWidget(ScoreSheet old) {
    super.didUpdateWidget(old);
    if (old.through != widget.through) {
      old.through.removeListener(_follow);
      widget.through.addListener(_follow);
    }
    if (old.notation != widget.notation) {
      _score = _width = _block = null;
      _failed = false;
      _playing.value = const {};
    }
  }

  @override
  void dispose() {
    widget.through.removeListener(_follow);
    _leaveBe?.cancel();
    _scroll.dispose();
    _playing.dispose();
    super.dispose();
  }

  // Called while laying out, whenever the width changes
  Future<void> _engrave(double width) async {
    _width = width;
    final notation = widget.notation;
    bool stale() => !mounted || _width != width || widget.notation != notation;
    try {
      final score = await widget.engraver.engrave(notation, width);
      if (stale()) return;
      setState(() {
        _failed = score.blocks.isEmpty;
        if (_failed) return;
        _score = score;
        _blocks = [for (final _ in score.blocks) GlobalKey()];
        _block = null;
      });
      if (_failed) return;
      widget.onScore?.call(score);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _follow();
      });
    } catch (_) {
      if (!stale()) setState(() => _failed = true);
    }
  }

  void _follow() {
    final score = _score, through = widget.through.value;
    if (score == null) return;
    final playing = through == null ? const <int>{} : score.playingAt(through * score.seconds);
    if (!setEquals(playing, _playing.value)) _playing.value = playing;
    if (playing.isEmpty) {
      _block = null;
      return;
    }
    final block = score.blocks.indexWhere((block) => playing.any(block.notes.containsKey));
    if (block < 0 || block == _block || _leaveBe != null) return;
    _block = block;
    _show(block);
  }

  // Keeps the line that's playing in view, along with the one after it
  void _show(int block) {
    if (!_scroll.hasClients) return;
    double? edge(int block, double alignment) {
      final box = _blocks[block].currentContext?.findRenderObject();
      return box == null ? null : RenderAbstractViewport.of(box).getOffsetToReveal(box, alignment).offset;
    }

    final top = edge(block, 0);
    final bottom = edge(math.min(block + 1, _blocks.length - 1), 1);
    if (top == null || bottom == null) return;
    final position = _scroll.position;
    if (position.pixels <= top && position.pixels >= bottom) return;
    final to = (top - 12).clamp(position.minScrollExtent, position.maxScrollExtent);
    _scroll.animateTo(to, duration: const Duration(milliseconds: 400), curve: Curves.easeInOut);
  }

  bool _scrolled(UserScrollNotification notification) {
    _leaveBe?.cancel();
    _leaveBe = Timer(const Duration(seconds: 4), () => _leaveBe = null);
    return false;
  }

  @override
  Widget build(BuildContext context) => ColoredBox(
    color: paperColor,
    child: LayoutBuilder(
      builder: (context, constraints) {
        final width = math.min(constraints.maxWidth - 24, 860).floorToDouble();
        if (width != _width && width > 100) _engrave(width);
        final score = _score;
        if (score == null) {
          return _failed ? widget.onError(context) : const Center(child: CircularProgressIndicator());
        }
        return Align(
          alignment: Alignment.topCenter,
          child: NotificationListener<UserScrollNotification>(
            onNotification: _scrolled,
            child: SingleChildScrollView(
              controller: _scroll,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 16),
              child: SizedBox(
                width: width,
                child: ScoreView(score: score, ink: inkColor, playing: _playing, blockKeys: _blocks),
              ),
            ),
          ),
        );
      },
    ),
  );
}

/// Draws an engraved score, one block below another.
class ScoreView extends StatelessWidget {
  const ScoreView({
    super.key,
    required this.score,
    required this.ink,
    this.playing,
    this.blockKeys,
  });
  final Score score;
  final Color ink;

  /// The notes to highlight, by number.
  final ValueListenable<Set<int>>? playing;
  final List<GlobalKey>? blockKeys;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      for (final (i, block) in score.blocks.indexed)
        // Shrinks anything engraved wider than the space there is
        AspectRatioBox(
          key: blockKeys?[i],
          block: block,
          // Apart, so that the highlight can move without drawing the score again
          child: RepaintBoundary(
            child: CustomPaint(
              painter: _PlayingPainter(block, playing),
              child: RepaintBoundary(
                child: CustomPaint(painter: _BlockPainter(block, ink)),
              ),
            ),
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

class _PlayingPainter extends CustomPainter {
  _PlayingPainter(this.block, this.playing) : super(repaint: playing);
  final ScoreBlock block;
  final ValueListenable<Set<int>>? playing;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / block.width);
    for (final note in playing?.value ?? const <int>{}) {
      final box = block.notes[note];
      if (box == null) continue;
      canvas.drawRRect(
        RRect.fromLTRBR(box.left - 1, box.top - 2, box.right + 1, box.bottom + 2, const Radius.circular(4)),
        Paint()..color = _playingColor,
      );
    }
  }

  @override
  bool shouldRepaint(_PlayingPainter old) => old.block != block || old.playing != playing;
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
