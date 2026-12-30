// Engraves ABC with abc2svg and reads the result into shapes Flutter can draw.
//
// abc2svg writes a small, regular subset of SVG: paths, rows of glyphs, and
// groups that translate, scale or rotate. The result only holds plain data, so
// it can be made on another isolate.
import 'dart:convert';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/services.dart' show rootBundle;
import 'package:xml/xml.dart';

import 'native.dart';

/// A note to play, in seconds at normal speed. [quick] is for grace notes, cuts
/// and the like.
typedef Note = ({double start, double duration, double pitch, bool quick});

/// Where a written note comes in its bar. [at], [beat] and [bar] are in 1/1536ths
/// of a whole note, and [rate] is how many of those there are to a second.
typedef Onset = ({double time, double at, double beat, double bar, double rate});

/// When a written note is played. [note] is the number of its [NoteBox].
typedef Mark = ({double time, int note, int voice});

/// Where a note is drawn in its block.
typedef NoteBox = ({double left, double top, double right, double bottom});

/// One staff system, or a block of text.
class ScoreBlock {
  const ScoreBlock(this.width, this.height, this.shapes, this.notes);
  final double width;
  final double height;
  final List<ScoreShape> shapes;

  /// By number, in the order they were drawn.
  final Map<int, NoteBox> notes;
}

/// [transform] is the affine matrix a, b, c, d, e, f, as in SVG.
sealed class ScoreShape {
  const ScoreShape(this.transform, this.color);
  final List<double> transform;

  /// 0xAARRGGBB, or null for the page's ink colour.
  final int? color;
}

class ScorePath extends ScoreShape {
  const ScorePath(super.transform, super.color, this.data, this.strokeWidth);
  final String data;

  /// Null for a filled shape.
  final double? strokeWidth;
}

class ScoreText extends ScoreShape {
  const ScoreText(
    super.transform,
    super.color,
    this.text,
    this.x,
    this.y,
    this.anchor,
    this.font,
  );
  final String text;
  final double x;
  final double y;

  /// How much of the width goes left of [x]: 0, 0.5 or 1.
  final double anchor;
  final ScoreFont font;
}

class ScoreFont {
  const ScoreFont(this.size, this.family, {this.bold = false, this.italic = false});
  final double size;

  /// 'music', 'serif', 'sans-serif' or 'monospace'.
  final String family;
  final bool bold;
  final bool italic;
}

class Score {
  Score(this.blocks, this.notes, this.onsets, this.marks, this.errors);
  final List<ScoreBlock> blocks;
  final List<Note> notes;
  final List<Onset> onsets;

  /// In order of time.
  final List<Mark> marks;
  final String errors;

  /// How long it takes to play at normal speed.
  late final double seconds = notes.fold(0, (end, note) => math.max(end, note.start + note.duration));

  /// The latest note in each voice at a [time], by number.
  Set<int> playingAt(double time) {
    final latest = <int, int>{};
    for (final mark in marks) {
      if (mark.time > time) break;
      latest[mark.voice] = mark.note;
    }
    return latest.values.toSet();
  }
}

const _setup = r'''
var svg = "", errors = "", drawing, drawn = 0, setTimeout = function () { return 0 };
abc2svg.loadjs = function (file, done, failed) { if (failed) failed() };
var user = {
  img_out: function (text) { svg += text + "\n" },
  errbld: function (severity, text) { errors += text + "\n" },
  read_file: function () { return null },
  // Called after drawing each symbol. Says where the notes are, for SvgReader
  anno_stop: function (type, start, stop, x, y, w, h, s) {
    if (type != "note") return;
    // Places in the ABC aren't enough, as macros put several notes in one
    s.drawn = ++drawn;
    drawing.out_svg('<rect class="abcr" data-note="' + s.drawn + '" x="');
    drawing.out_sxsy(x, '" y="', y);
    drawing.out_svg('" width="' + w.toFixed(1) + '" height="' + drawing.ah(h).toFixed(1) + '"/>\n');
  }
};
function draw(notation, options) {
  var abc = drawing = new abc2svg.Abc(user);
  svg = errors = "";
  abc.tosvg("options", options);
  abc.tosvg("tune", notation);
  return abc;
}
// Slurs are the brackets that don't start a tuplet
function withoutSlurs(notation) {
  return notation.split("\n").map(function (line) {
    if (/^([A-Za-z]:|%)/.test(line)) return line;
    return line.replace(/"[^"]*"|![^!]*!|\((?!\d)|\)/g, function (part) {
      return part.length > 1 ? part : "";
    });
  }).join("\n");
}
// Adds the last ending, unless playback stopped after reaching the final note
function addLastEnding(first, notes, played, play) {
  var NOTE = abc2svg.C.NOTE, BAR = abc2svg.C.BAR, ending = null, final = null, offset, s;
  for (s = first; s; s = s.ts_next) {
    if (s.type == BAR && s.text && s.text[0] > "1" && s.text[0] <= "9") ending = s;
    if (s.type == NOTE) final = s;
  }
  if (!ending || !notes.length || played == final) return;
  s = notes[notes.length - 1];
  offset = s[0] + s[1] - ending.ptim;
  for (s = ending.ts_next; s; s = s.ts_next) {
    if (s.type == NOTE) {
      s.notes.forEach(function (note) {
        if (!note.tie_s) play(s, note.midi, s.ptim + offset, s.pdur);
      });
    }
  }
}
function engrave(notation, options) {
  var abc, notes = [], onsets = [], marks = [], tune, audio, player, play, played = null;
  try {
    abc = draw(notation, options);
  } catch (e) {
    // abc2svg can't place some slurs, such as ones left open at a line end
    abc = draw(withoutSlurs(notation), options);
  }
  tune = abc.tunes[0];
  if (tune) {
    markBeats(tune[0], tune[1]);
    audio = ToAudio();
    audio.add(tune[0], tune[1], tune[3]);
    play = ornamentPlayer(tune[0], notes, onsets, marks);
    player = {
      conf: { speed: 1 }, tgen: 3600, v_c: [], c_i: [],
      stop: false, s_end: null, s_cur: tune[0], repn: false, repv: 0,
      // play_next starts 0.3 s after the current time
      get_time: function () { return -.3 },
      midi_ctrl: function () {}, midi_prog: function () {},
      note_run: function (po, s, pitch, start, duration) {
        play(s, pitch, start, duration);
        played = s;
      }
    };
    try {
      abc2svg.play_next(player);
    } catch (e) {
      // It can run off the end at a tune's final repeat
      errors += "Playback: " + e.message + "\n";
      addLastEnding(tune[0], notes, played, play);
    }
  }
  return JSON.stringify({ svg: svg, notes: notes, onsets: onsets, marks: marks, errors: errors });
}
''';

class ScoreEngraver {
  ScoreEngraver(this._scripts);
  final List<String> _scripts;

  static Future<ScoreEngraver> load() async => ScoreEngraver([
    await rootBundle.loadString('assets/js/abc2svg.js'),
    await rootBundle.loadString('assets/js/playback.js'),
    await rootBundle.loadString('assets/js/ornaments.js'),
  ]);

  /// Engraves [notation] to fit [width] logical pixels.
  Future<Score> engrave(String notation, double width) {
    final scripts = _scripts;
    return Isolate.run(() => engraveSync(scripts, notation, width));
  }

  static Score engraveSync(List<String> scripts, String notation, double width) {
    final options = [
      '%%pagewidth ${width.floor()}px',
      '%%leftmargin 0',
      '%%rightmargin 0',
      '%%topspace 0',
      '%%titlefont serif 20',
      '%%stretchlast 0.7',
      // Standard ABC shorthands that abc2svg doesn't start with
      'U:R=!roll!',
      'U:J=!slide!',
      // Narrow screens can't hold the original lines, so refill them
      if (width < 600) '%%linebreak <none>',
      '',
    ].join('\n');
    final result = jsonDecode(
      runScripts([
        ...scripts,
        _setup,
        'engrave(${jsonEncode(_clean(notation))}, ${jsonEncode(options)})',
      ]),
    ) as Map<String, dynamic>;
    return Score(
      SvgReader().read(result['svg'] as String),
      [
        for (final note in result['notes'] as List)
          (
            start: (note[0] as num).toDouble(),
            duration: (note[1] as num).toDouble(),
            pitch: (note[2] as num).toDouble(),
            quick: note[3] == 1,
          ),
      ],
      [
        for (final onset in result['onsets'] as List)
          (
            time: (onset[0] as num).toDouble(),
            at: (onset[1] as num).toDouble(),
            beat: (onset[2] as num).toDouble(),
            bar: (onset[3] as num).toDouble(),
            rate: (onset[4] as num).toDouble(),
          ),
      ],
      [
        for (final mark in result['marks'] as List)
          (time: (mark[0] as num).toDouble(), note: mark[1] as int, voice: mark[2] as int),
      ]..sort((a, b) => a.time.compareTo(b.time)),
      result['errors'] as String,
    );
  }

  // A blank line ends a tune in ABC, but some collections have stray ones
  static String _clean(String notation) => notation
      // Older ways to write ornaments
      .replaceAllMapped(RegExp(r'\+(slide|trill|roll|turn|mordent)\+'), (m) => '!${m[1]}!')
      .replaceAll('!tr!', '!trill!')
      .replaceAll(RegExp(r'\r\n?'), '\n')
      .split('\n')
      .where((line) => line.trim().isNotEmpty)
      .join('\n');
}

class _Style {
  const _Style({this.color, this.stroked = false, this.filled = true, this.strokeWidth = 0.7, this.anchor = 0, this.font = const ScoreFont(12, 'serif')});
  final int? color;
  final bool stroked;
  final bool filled;
  final double strokeWidth;
  final double anchor;
  final ScoreFont font;

  _Style copyWith({int? color, bool? stroked, bool? filled, double? strokeWidth, double? anchor, ScoreFont? font}) => _Style(
    color: color ?? this.color,
    stroked: stroked ?? this.stroked,
    filled: filled ?? this.filled,
    strokeWidth: strokeWidth ?? this.strokeWidth,
    anchor: anchor ?? this.anchor,
    font: font ?? this.font,
  );
}

class SvgReader {
  // Later systems reuse the classes and shapes that earlier ones define
  final _classes = <String, Map<String, String>>{};
  final _definitions = <String, XmlElement>{};
  var _notes = <int, NoteBox>{};

  List<ScoreBlock> read(String svg) {
    final blocks = <ScoreBlock>[];
    final document = XmlDocumentFragment.parse(svg);
    for (final root in document.childElements) {
      // Text blocks may be wrapped in other elements
      final images = root.localName == 'svg'
          ? [root]
          : root.findAllElements('svg').toList();
      for (final image in images) {
        final size = _numbers(image.getAttribute('viewBox') ?? '');
        if (size.length < 4) continue;
        // The image itself uses classes from the styles inside it
        for (final style in image.findElements('style')) {
          _readClasses(style.innerText);
        }
        final shapes = <ScoreShape>[];
        _notes = {};
        _children(image, [1, 0, 0, 1, -size[0], -size[1]], _style(image, const _Style()), shapes);
        blocks.add(ScoreBlock(size[2], size[3], shapes, _notes));
      }
    }
    return blocks;
  }

  void _children(XmlElement parent, List<double> matrix, _Style style, List<ScoreShape> out) {
    for (final child in parent.childElements) {
      _element(child, matrix, style, out);
    }
  }

  void _element(XmlElement element, List<double> matrix, _Style inherited, List<ScoreShape> out) {
    switch (element.localName) {
      case 'style':
        return; // see read
      case 'defs':
        for (final definition in element.descendantElements) {
          final id = definition.getAttribute('id');
          if (id != null) _definitions[id] = definition;
        }
        return;
    }
    final style = _style(element, inherited);
    final transform = _transform(element.getAttribute('transform'), matrix);
    switch (element.localName) {
      case 'g' || 'svg' || 'a':
        _children(element, transform, style, out);
      case 'use':
        final link = element.getAttribute('xlink:href') ?? element.getAttribute('href') ?? '';
        final target = _definitions[link.replaceFirst('#', '')];
        if (target != null) {
          _element(target, _multiply(transform, [1, 0, 0, 1, _number(element, 'x'), _number(element, 'y')]), style, out);
        }
      case 'path':
        _path(element.getAttribute('d') ?? '', transform, style, out);
      case 'rect':
        final w = _number(element, 'width'), h = _number(element, 'height');
        final x = _number(element, 'x'), y = _number(element, 'y');
        if (element.getAttribute('class') == 'abcr') {
          // Not drawn. See anno_stop
          final note = int.tryParse(element.getAttribute('data-note') ?? '');
          if (note != null) _notes[note] = _box(transform, x, y, w, h);
          return;
        }
        _path('M$x ${y}h${w}v${h}h${-w}z', transform, style, out);
      case 'circle' || 'ellipse':
        final rx = _number(element, element.localName == 'circle' ? 'r' : 'rx');
        final ry = element.localName == 'circle' ? rx : _number(element, 'ry');
        _path(
          'M${_number(element, 'cx') - rx} ${_number(element, 'cy')}'
          'a$rx $ry 0 1 0 ${rx * 2} 0a$rx $ry 0 1 0 ${-rx * 2} 0z',
          transform, style, out);
      case 'text':
        _text(element, transform, style, out);
    }
  }

  static NoteBox _box(List<double> m, double x, double y, double w, double h) {
    final xs = [m[0] * x + m[2] * y + m[4], m[0] * (x + w) + m[2] * (y + h) + m[4]];
    final ys = [m[1] * x + m[3] * y + m[5], m[1] * (x + w) + m[3] * (y + h) + m[5]];
    return (left: xs.reduce(math.min), top: ys.reduce(math.min), right: xs.reduce(math.max), bottom: ys.reduce(math.max));
  }

  void _path(String data, List<double> matrix, _Style style, List<ScoreShape> out) {
    if (style.filled) out.add(ScorePath(matrix, style.color, data, null));
    if (style.stroked) out.add(ScorePath(matrix, style.color, data, style.strokeWidth));
  }

  void _text(XmlElement element, List<double> matrix, _Style style, List<ScoreShape> out) {
    final xs = _numbers(element.getAttribute('x') ?? '0');
    final ys = _numbers(element.getAttribute('y') ?? '0');
    final spans = element.childElements.where((e) => e.localName == 'tspan').toList();
    if (spans.isNotEmpty) {
      // Mixed styles in one line: draw as one run in the main style
      final position = spans.first.getAttribute('x');
      final x = position == null ? xs.first : _numbers(position).first;
      out.add(ScoreText(matrix, style.color, element.innerText, x, ys.first, style.anchor, style.font));
      return;
    }
    final text = element.innerText.replaceAll('\n', '');
    if (text.trim().isEmpty) return;
    if (xs.length == 1 && ys.length == 1) {
      out.add(ScoreText(matrix, style.color, text, xs.first, ys.first, style.anchor, style.font));
      return;
    }
    // A position for each character, and anything left over follows the last
    final glyphs = text.runes.map(String.fromCharCode).toList();
    final positions = math.max(xs.length, ys.length);
    for (var i = 0; i < math.min(glyphs.length, positions); i++) {
      final last = i == positions - 1;
      out.add(ScoreText(
        matrix, style.color, last ? glyphs.sublist(i).join() : glyphs[i],
        xs[math.min(i, xs.length - 1)], ys[math.min(i, ys.length - 1)],
        style.anchor, style.font));
    }
  }

  void _readClasses(String css) {
    // Embedded fonts hold no classes, and their data is long
    final rules = css.replaceAll(RegExp(r'@font-face\s*\{[^}]*\}'), '');
    for (final rule in RegExp(r'([^{}]+)\{([^}]*)\}').allMatches(rules)) {
      final properties = <String, String>{
        for (final entry in rule[2]!.split(';'))
          if (entry.contains(':'))
            entry.substring(0, entry.indexOf(':')).trim(): entry.substring(entry.indexOf(':') + 1).trim(),
      };
      for (final selector in rule[1]!.split(',')) {
        final name = selector.trim();
        if (RegExp(r'^\.[\w-]+$').hasMatch(name)) {
          (_classes[name.substring(1)] ??= {}).addAll(properties);
        }
      }
    }
  }

  _Style _style(XmlElement element, _Style style) {
    for (final name in (element.getAttribute('class') ?? '').split(' ')) {
      _classes[name]?.forEach((key, value) => style = _apply(style, key, value));
    }
    for (final attribute in element.attributes) {
      if (attribute.localName == 'style') {
        for (final entry in attribute.value.split(';')) {
          final colon = entry.indexOf(':');
          if (colon > 0) style = _apply(style, entry.substring(0, colon).trim(), entry.substring(colon + 1).trim());
        }
      } else {
        style = _apply(style, attribute.localName, attribute.value);
      }
    }
    return style;
  }

  _Style _apply(_Style style, String key, String value) => switch (key) {
    'font' => style.copyWith(font: _font(value)),
    'color' => style.copyWith(color: _color(value)),
    'fill' => style.copyWith(filled: value != 'none', color: _color(value)),
    'stroke' => style.copyWith(stroked: value != 'none', color: _color(value)),
    'stroke-width' => style.copyWith(strokeWidth: double.tryParse(value.replaceAll('px', ''))),
    'text-anchor' => style.copyWith(anchor: switch (value) { 'middle' => 0.5, 'end' => 1, _ => 0 }),
    _ => style,
  };

  static ScoreFont _font(String value) {
    final size = RegExp(r'([\d.]+)px').firstMatch(value);
    final family = value.contains('music')
        ? 'music'
        : value.contains('sans')
        ? 'sans-serif'
        : value.contains('mono')
        ? 'monospace'
        : 'serif';
    return ScoreFont(
      double.tryParse(size?[1] ?? '') ?? 12, family,
      bold: value.contains('bold'), italic: value.contains('italic') || value.contains('oblique'));
  }

  static int? _color(String value) {
    final hex = RegExp(r'^#([0-9a-fA-F]{6})$').firstMatch(value);
    if (hex != null) return 0xff000000 | int.parse(hex[1]!, radix: 16);
    return const {'red': 0xffd32f2f, 'blue': 0xff1565c0, 'green': 0xff2e7d32}[value];
  }

  static List<double> _transform(String? value, List<double> matrix) {
    if (value == null) return matrix;
    for (final step in RegExp(r'(\w+)\(([^)]*)\)').allMatches(value)) {
      final n = _numbers(step[2]!);
      if (n.isEmpty) continue;
      final second = n.length > 1 ? n[1] : null;
      switch (step[1]) {
        case 'translate':
          matrix = _multiply(matrix, [1, 0, 0, 1, n[0], second ?? 0]);
        case 'scale':
          matrix = _multiply(matrix, [n[0], 0, 0, second ?? n[0], 0, 0]);
        case 'rotate':
          final angle = n[0] * math.pi / 180;
          matrix = _multiply(matrix, [math.cos(angle), math.sin(angle), -math.sin(angle), math.cos(angle), 0, 0]);
        case 'matrix' when n.length == 6:
          matrix = _multiply(matrix, n);
      }
    }
    return matrix;
  }

  static List<double> _multiply(List<double> m, List<double> n) => [
    m[0] * n[0] + m[2] * n[1],
    m[1] * n[0] + m[3] * n[1],
    m[0] * n[2] + m[2] * n[3],
    m[1] * n[2] + m[3] * n[3],
    m[0] * n[4] + m[2] * n[5] + m[4],
    m[1] * n[4] + m[3] * n[5] + m[5],
  ];

  static List<double> _numbers(String text) => [
    for (final match in RegExp(r'[-+]?(?:\d+\.?\d*|\.\d+)').allMatches(text)) double.parse(match[0]!),
  ];

  static double _number(XmlElement element, String name) =>
      double.tryParse(element.getAttribute(name) ?? '') ?? 0;
}

Future<Uint8List> loadSoundFont() async {
  final data = await rootBundle.load('assets/sounds/tunepal.sf2');
  return data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
}
