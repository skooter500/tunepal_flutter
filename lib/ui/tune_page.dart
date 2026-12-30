import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../core/instruments.dart';
import '../core/microphone.dart';
import '../core/native.dart' as native;
import '../core/performance.dart';
import '../core/score.dart';
import '../core/sharing.dart';
import '../core/tune.dart';
import '../main.dart';
import 'actions.dart';
import 'edit_page.dart';
import 'player_bar.dart';
import 'score_view.dart';
import 'sets_page.dart';

class TunePage extends StatefulWidget {
  const TunePage({super.key, required this.services, required this.tune});
  final Services services;
  final Tune tune;

  @override
  State<TunePage> createState() => _TunePageState();
}

class _TunePageState extends State<TunePage> with WidgetsBindingObserver {
  // The player's own version if they have saved it, which they may have edited
  late var _tune = widget.services.library.withNotation(
    widget.services.myTunes.find(widget.tune.tunepalId) ?? widget.tune,
  );
  String get _notation => _tune.notation!;
  var _showAbc = false;

  Score? _score;
  Object? _error;
  double? _width;

  late var _program = widget.services.preferences.getInt('program') ?? instruments.keys.first;
  late var _natural = widget.services.preferences.getBool('natural') ?? true;
  var _speed = 1.0;
  var _playing = false;
  var _preparing = false;
  // Rises with each change, so that a slow synth result can tell it's stale
  var _request = 0;
  int _loopFrames = 0;
  var _progress = 0.0;
  Timer? _ticker;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _request++;
    _ticker?.cancel();
    native.playStop();
    keepAwake(false);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused && _playing) _pause();
  }

  void _say(String message, {SnackBarAction? action}) => ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(message), action: action));

  void _toggleSaved() {
    final myTunes = widget.services.myTunes;
    if (myTunes.find(_tune.tunepalId) == null) {
      myTunes.add([_tune]);
      _say('Added to My Tunes');
    } else {
      removeTune(ScaffoldMessenger.of(context), myTunes, _tune);
    }
  }

  Future<void> _edit() async {
    final edited = await Navigator.of(context).push(
      MaterialPageRoute<Tune>(builder: (_) => EditPage(services: widget.services, tune: _tune)),
    );
    if (edited == null || !mounted) return;
    _pause();
    setState(() {
      _tune = edited;
      _progress = 0;
      _score = _error = _width = null;
    });
  }

  Future<void> _copyLink() async {
    await Clipboard.setData(ClipboardData(text: _tune.link!));
    if (mounted) _say('Link copied');
  }

  // Called while laying out, whenever the width changes
  Future<void> _engrave(double width) async {
    _width = width;
    try {
      final score = await widget.services.engraver.engrave(_notation, width);
      if (!mounted || _width != width) return;
      setState(() {
        if (score.blocks.isEmpty) {
          _error = 'empty';
        } else {
          _score = score;
        }
      });
    } catch (error) {
      if (mounted && _width == width) setState(() => _error = error);
    }
  }

  Future<void> _play() async {
    final score = _score;
    if (score == null) return;
    final request = ++_request;
    setState(() => _preparing = true);
    final soundFont = await widget.services.soundFont;
    final audio = await synthesise(
      soundFont,
      score,
      type: _tune.type,
      speed: _speed,
      program: _program,
      natural: _natural,
    );
    await preparePlayback();
    if (audio == null) {
      if (mounted) _failed('Couldn\'t make the sound for this tune.');
      return;
    }
    if (!mounted || request != _request) {
      native.discardAudio(audio);
      return;
    }
    // Speed and instrument changes carry on from the same place in the tune
    final error = native.playStart([audio], startFrame: (_progress * audio.loopFrames).floor());
    if (error != 0) {
      _failed('Couldn\'t play: ${native.audioError(error)}');
      return;
    }
    _loopFrames = audio.loopFrames;
    keepAwake(true);
    _ticker?.cancel();
    _ticker = Timer.periodic(const Duration(milliseconds: 100), (_) {
      setState(() => _progress = native.playPosition() / math.max(1, _loopFrames));
    });
    setState(() {
      _preparing = false;
      _playing = true;
    });
  }

  void _failed(String message) {
    setState(() => _preparing = _playing = false);
    _say(message);
  }

  void _pause() {
    _request++;
    _ticker?.cancel();
    native.playStop();
    keepAwake(false);
    setState(() => _playing = _preparing = false);
  }

  void _restartIfPlaying() {
    if (_playing || _preparing) _play();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(_tune.title, style: theme.textTheme.titleMedium, overflow: TextOverflow.ellipsis),
            Text(_tune.details, style: theme.textTheme.bodySmall, overflow: TextOverflow.ellipsis),
          ],
        ),
        actions: [
          ListenableBuilder(
            listenable: widget.services.myTunes,
            builder: (context, _) {
              final saved = widget.services.myTunes.find(_tune.tunepalId) != null;
              return IconButton(
                tooltip: saved ? 'Remove from My Tunes' : 'Add to My Tunes',
                isSelected: saved,
                onPressed: _toggleSaved,
                icon: const Icon(Icons.bookmark_add_outlined),
                selectedIcon: const Icon(Icons.bookmark),
              );
            },
          ),
          if (canShare)
            Builder(
              builder: (context) => IconButton(
                tooltip: 'Share',
                onPressed: () => share(context, [_tune], _tune.title),
                icon: Icon(Icons.adaptive.share),
              ),
            ),
          PopupMenuButton<VoidCallback>(
            onSelected: (action) => action(),
            itemBuilder: (context) => [
              PopupMenuItem(
                value: () => setState(() => _showAbc = !_showAbc),
                child: Text(_showAbc ? 'Show score' : 'Show ABC'),
              ),
              PopupMenuItem(
                value: () => addToSet(this.context, widget.services, _tune),
                child: const Text('Add to set'),
              ),
              PopupMenuItem(value: _edit, child: const Text('Edit')),
              if (canSaveFiles)
                PopupMenuItem(
                  value: () => saveAs(this.context, [_tune], _tune.title),
                  child: const Text('Save as ABC file'),
                ),
              if (_tune.link != null)
                PopupMenuItem(value: _copyLink, child: const Text('Copy link')),
            ],
          ),
        ],
      ),
      body: _showAbc
          ? _abc()
          : ColoredBox(
              color: paperColor,
              child: LayoutBuilder(builder: (context, constraints) => _sheet(constraints.maxWidth)),
            ),
      bottomNavigationBar: PlayerBar(
        progress: _progress,
        playing: _playing || _preparing,
        onPlay: _score == null || _score!.notes.isEmpty ? null : _play,
        onPause: _pause,
        speed: _speed,
        onSpeed: (speed) => setState(() => _speed = speed),
        onSpeedChosen: _restartIfPlaying,
        natural: _natural,
        onNatural: (natural) {
          setState(() => _natural = natural);
          widget.services.preferences.setBool('natural', natural);
          _restartIfPlaying();
        },
        program: _program,
        onProgram: (program) {
          setState(() => _program = program);
          widget.services.preferences.setInt('program', program);
          _restartIfPlaying();
        },
      ),
    );
  }

  Widget _abc({String? message, Color? color}) => SingleChildScrollView(
    padding: const EdgeInsets.all(16),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (message != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 16),
            child: Text(message, style: TextStyle(color: color)),
          ),
        SelectableText(
          _notation,
          style: TextStyle(fontFamily: 'monospace', height: 1.4, color: color),
        ),
      ],
    ),
  );

  Widget _sheet(double available) {
    final width = math.min(available - 24, 860).floorToDouble();
    if (width != _width && width > 100) _engrave(width);
    if (_error != null && _score == null) {
      return _abc(message: 'This tune can\'t be drawn as a score, so here is its ABC.', color: inkColor);
    }
    final score = _score;
    if (score == null) return const Center(child: CircularProgressIndicator());
    return Align(
      alignment: Alignment.topCenter,
      child: SingleChildScrollView(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 16),
        child: SizedBox(width: width, child: ScoreView(score: score, ink: inkColor)),
      ),
    );
  }
}
