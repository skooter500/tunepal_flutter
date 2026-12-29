import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../core/abc.dart';
import '../core/score.dart';
import '../core/tune.dart';
import '../main.dart';
import 'score_view.dart';

/// Edits a tune's ABC, or writes a new one, with the score updating below.
/// Saves to My Tunes and returns the saved tune.
class EditPage extends StatefulWidget {
  const EditPage({super.key, required this.services, this.tune});
  final Services services;
  final Tune? tune;

  @override
  State<EditPage> createState() => _EditPageState();
}

class _EditPageState extends State<EditPage> {
  static const _template = 'X:1\nT:\nR:reel\nM:4/4\nL:1/8\nK:D\n';

  late final _start = widget.tune?.notation ?? _template;
  late final _abc = TextEditingController(text: _start);
  Timer? _typing;
  Score? _score;
  double _width = 0;

  @override
  void initState() {
    super.initState();
    if (widget.tune == null) {
      // Ready to type the title
      _abc.selection = TextSelection.collapsed(offset: _template.indexOf('T:') + 2);
    }
  }

  @override
  void dispose() {
    _typing?.cancel();
    _abc.dispose();
    super.dispose();
  }

  Future<void> _preview() async {
    final text = _abc.text, width = _width;
    Score? score;
    try {
      score = await widget.services.engraver.engrave(text, width);
    } catch (_) {
      // Half-typed ABC: keep showing the last good score
      return;
    }
    if (mounted && text == _abc.text && width == _width) setState(() => _score = score);
  }

  void _save() {
    var text = _abc.text.trim();
    if (!RegExp(r'^[Xx]:', multiLine: true).hasMatch(text)) text = 'X:1\n$text';
    final old = widget.tune;
    final tune = tuneFromAbc(
      text,
      tunepalId: old?.tunepalId ?? newTunepalId(),
      source: old?.source ?? '',
    );
    final problem = !RegExp(r'^T:\s*\S', multiLine: true).hasMatch(text)
        ? 'Add a title after T:'
        : tune.key.isEmpty
        ? 'Add a key after K:, such as K:D'
        : null;
    if (problem != null) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(problem)));
      return;
    }
    widget.services.myTunes.save(tune);
    Navigator.of(context).pop(tune);
  }

  Future<void> _confirmDiscard() async {
    final discard = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Discard your changes?'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Keep editing')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Discard')),
        ],
      ),
    );
    if ((discard ?? false) && mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: _abc,
    builder: (context, page) => PopScope<Tune>(
      canPop: _abc.text == _start,
      onPopInvokedWithResult: (popped, _) {
        if (!popped) _confirmDiscard();
      },
      child: page!,
    ),
    child: Scaffold(
      appBar: AppBar(
        title: Text(widget.tune == null ? 'New tune' : 'Edit tune'),
        actions: [
          FilledButton(onPressed: _save, child: const Text('Save')),
          const SizedBox(width: 12),
        ],
      ),
      body: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: TextField(
                controller: _abc,
                autofocus: widget.tune == null,
                expands: true,
                maxLines: null,
                textAlignVertical: TextAlignVertical.top,
                autocorrect: false,
                enableSuggestions: false,
                keyboardType: TextInputType.multiline,
                style: const TextStyle(fontFamily: 'monospace', height: 1.4),
                decoration: const InputDecoration(
                  border: InputBorder.none,
                  contentPadding: EdgeInsets.all(16),
                ),
                onChanged: (_) {
                  _typing?.cancel();
                  _typing = Timer(const Duration(milliseconds: 400), _preview);
                },
              ),
            ),
            Expanded(
              child: ColoredBox(
                color: paperColor,
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    final width = (constraints.maxWidth - 24).clamp(100.0, 860.0).floorToDouble();
                    if (width != _width) {
                      _width = width;
                      _preview();
                    }
                    final score = _score;
                    return Align(
                      alignment: Alignment.topCenter,
                      child: SingleChildScrollView(
                        padding: const EdgeInsets.all(12),
                        child: SizedBox(
                          width: width,
                          child: score == null ? null : ScoreView(score: score, ink: inkColor),
                        ),
                      ),
                    );
                  },
                ),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}
