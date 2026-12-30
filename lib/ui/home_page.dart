import 'dart:async';
import 'dart:math' as math;

import 'package:file_selector/file_selector.dart';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import '../core/instruments.dart';
import '../core/library.dart';
import '../core/microphone.dart';
import '../core/native.dart' as native;
import '../core/tune.dart';
import '../main.dart';
import 'book_filter.dart';
import 'choice.dart';
import 'logo.dart';
import 'tune_page.dart';

enum _Activity { idle, recording, searching }

class HomePage extends StatefulWidget {
  const HomePage({super.key, required this.services, required this.active});
  final Services services;

  /// Whether this is the tab on show.
  final bool active;

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  // How much music to search with, and the longest to wait for it
  static const _musicSeconds = 12.0;
  static const _recordSeconds = 40.0;
  static const _sampleRate = 22050;
  // Too few notes to search with
  static const _minimumSeconds = 3.0;

  final _query = TextEditingController();
  var _activity = _Activity.idle;
  var _seconds = 0.0;
  var _level = 0.0;
  Timer? _poll;

  /// Null until there has been a search.
  List<Tune>? _tunes;
  String? _notes;
  Float32List? _recording;

  late var _fundamental = widget.services.preferences.getInt('fundamental') ?? 3;
  var _rhythm = Rhythm.any;

  /// Ids of the tune books to search, or empty for all.
  late var _books = savedBooks(widget.services);

  @override
  void didUpdateWidget(HomePage old) {
    super.didUpdateWidget(old);
    if (!widget.active && _activity == _Activity.recording) {
      _poll?.cancel();
      native.recordStop();
      _activity = _Activity.idle;
    }
  }

  @override
  void dispose() {
    _poll?.cancel();
    if (_activity == _Activity.recording) native.recordStop();
    _query.dispose();
    super.dispose();
  }

  void _say(String message) => ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(message)));

  Future<void> _record() async {
    FocusScope.of(context).unfocus();
    if (!await requestMicrophone()) {
      if (mounted) _say('Tunepal needs the microphone to hear you. You can allow it in your device\'s settings.');
      return;
    }
    if (!mounted || _activity != _Activity.idle) return;
    final error = native.recordStart(_recordSeconds);
    if (error != 0) {
      _say('Couldn\'t start recording: ${native.audioError(error)}');
      return;
    }
    setState(() {
      _activity = _Activity.recording;
      _seconds = 0;
      _level = 0;
    });
    final started = DateTime.now();
    _poll = Timer.periodic(const Duration(milliseconds: 50), (_) {
      final state = native.recordPoll();
      // Counts from when the playing starts, so there's no rush to get ready
      final seconds = state.music / _sampleRate;
      setState(() {
        _seconds = seconds;
        _level = math.max(state.level, _level * 0.85);
      });
      final full = state.samples >= _recordSeconds * _sampleRate;
      if (full && seconds == 0) {
        _stopRecording();
        _say('Couldn\'t hear a tune. Try again, closer to the microphone.');
      } else if (full || seconds >= _musicSeconds) {
        _finishRecording();
      } else if (state.samples == 0 && DateTime.now().difference(started).inSeconds >= 4) {
        _stopRecording();
        _say('No sound is coming from the microphone.');
      }
    });
  }

  void _stopRecording() {
    _poll?.cancel();
    native.recordStop();
    setState(() => _activity = _Activity.idle);
  }

  Future<void> _finishRecording() async {
    _stopRecording();
    final samples = _music(native.recordRead());
    if (samples.length < _minimumSeconds * _sampleRate) {
      _say('Play for at least ${_minimumSeconds.toInt()} seconds.');
      return;
    }
    await _searchPlayed(samples);
  }

  Future<void> _openRecording() async {
    final file = await openFile(
      acceptedTypeGroups: const [
        XTypeGroup(
          label: 'Recordings',
          extensions: ['wav', 'mp3', 'flac'],
          mimeTypes: ['audio/*'],
          uniformTypeIdentifiers: ['public.audio'],
        ),
      ],
    );
    if (file == null || !mounted) return;
    final path = file.path;
    final samples = await compute(native.decodeFile, path);
    if (!mounted) return;
    if (samples == null) {
      _say('Tunepal can open WAV, MP3 and FLAC recordings.');
      return;
    }
    await _searchPlayed(_music(samples));
  }

  /// The first part of the playing in a recording, without any quiet before it.
  static Float32List _music(Float32List samples) {
    final music = native.trimToMusic(samples);
    return music.sublist(0, math.min(music.length, (_musicSeconds * _sampleRate).toInt()));
  }

  Future<void> _searchPlayed(Float32List samples) async {
    setState(() => _activity = _Activity.searching);
    try {
      final result = await widget.services.library.searchPlayed(
        samples,
        fundamental: _fundamental,
        rhythm: _rhythm,
        books: _books,
      );
      if (!mounted) return;
      if (result.notes.isEmpty) {
        _say('Couldn\'t hear any notes. Try again, closer to the microphone.');
        return;
      }
      _query.clear();
      setState(() {
        _recording = samples;
        _notes = result.notes;
        _tunes = result.tunes;
      });
    } finally {
      if (mounted) setState(() => _activity = _Activity.idle);
    }
  }

  void _searchTitles(String text) => setState(() {
    _notes = _recording = null;
    _tunes = text.trim().isEmpty
        ? null
        : widget.services.library.searchTitles(text, rhythm: _rhythm, books: _books);
  });

  void _clear() {
    _query.clear();
    _searchTitles('');
  }

  void _setRhythm(Rhythm rhythm) {
    setState(() => _rhythm = rhythm);
    _searchAgain();
  }

  Future<void> _chooseBooks() async {
    FocusScope.of(context).unfocus();
    final books = await chooseBooks(context, widget.services, _books);
    if (!mounted || setEquals(books, _books)) return;
    setState(() => _books = books);
    _searchAgain();
  }

  void _searchAgain() {
    if (_recording case final recording?) {
      _searchPlayed(recording);
    } else {
      _searchTitles(_query.text);
    }
  }

  void _setFundamental(int fundamental) {
    setState(() => _fundamental = fundamental);
    widget.services.preferences.setInt('fundamental', fundamental);
    if (_recording case final recording?) _searchPlayed(recording);
  }

  @override
  Widget build(BuildContext context) {
    final tunes = _tunes;
    return PopScope(
      canPop: tunes == null || !widget.active,
      onPopInvokedWithResult: (popped, _) {
        if (!popped && widget.active) _clear();
      },
      child: Scaffold(
        body: SafeArea(
          bottom: false,
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 720),
              child: Column(
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
                    child: SearchBar(
                      controller: _query,
                      hintText: 'Search by title',
                      elevation: const WidgetStatePropertyAll(0),
                      leading: const Padding(
                        padding: EdgeInsets.symmetric(horizontal: 8),
                        child: Icon(Icons.search),
                      ),
                      trailing: [
                        if (tunes != null)
                          IconButton(tooltip: 'Clear', onPressed: _clear, icon: const Icon(Icons.close)),
                      ],
                      onChanged: _searchTitles,
                    ),
                  ),
                  _filters(),
                  Expanded(child: tunes == null ? _recorder(context) : _results(context, tunes)),
                ],
              ),
            ),
          ),
        ),
        floatingActionButton: tunes == null
            ? null
            : FloatingActionButton.extended(
                onPressed: _activity == _Activity.idle
                    ? () {
                        _clear();
                        _record();
                      }
                    : null,
                icon: const Icon(Icons.mic),
                label: const Text('Play a tune'),
              ),
      ),
    );
  }

  Widget _filters() => SingleChildScrollView(
    scrollDirection: Axis.horizontal,
    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
    child: Row(
      spacing: 8,
      children: [
        Choice(
          label: _rhythm.label,
          tooltip: 'Rhythm',
          value: _rhythm,
          options: {for (final rhythm in Rhythm.values) rhythm: rhythm.label},
          onSelected: _setRhythm,
        ),
        BookFilterChip(library: widget.services.library, books: _books, onPressed: _chooseBooks),
        Choice(
          label: 'Instrument in ${fundamentals[_fundamental]}',
          tooltip: 'Key of your instrument',
          value: _fundamental,
          options: {for (final (i, name) in fundamentals.indexed) i: name},
          onSelected: _setFundamental,
        ),
      ],
    ),
  );

  Widget _recorder(BuildContext context) {
    final theme = Theme.of(context);
    final recording = _activity == _Activity.recording;
    final waiting = recording && _seconds == 0;
    final remaining = (_musicSeconds - _seconds).ceil();
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Column(
          children: [
            const TunepalLogo(width: 220),
            const SizedBox(height: 32),
            _RecordButton(
              activity: _activity,
              progress: _seconds / _musicSeconds,
              level: _level,
              onPressed: switch (_activity) {
                _Activity.idle => _record,
                _Activity.recording => _finishRecording,
                _Activity.searching => null,
              },
            ),
            const SizedBox(height: 24),
            Text(
              switch (_activity) {
                _Activity.idle => 'Play a tune to find it',
                _Activity.recording => waiting ? 'Listening…' : 'Listening… $remaining s',
                _Activity.searching => 'Searching…',
              },
              style: theme.textTheme.headlineSmall,
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 4),
            Text(
              waiting ? 'Start whenever you\'re ready' : '',
              style: theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant),
            ),
            const SizedBox(height: 4),
            // Keeps its height, so that the button doesn't move
            SizedBox(
              height: 48,
              child: recording
                  ? TextButton(onPressed: _stopRecording, child: const Text('Cancel'))
                  : _activity == _Activity.idle
                  ? TextButton.icon(
                      onPressed: _openRecording,
                      icon: const Icon(Icons.audio_file_outlined),
                      label: const Text('Open a recording'),
                    )
                  : null,
            ),
          ],
        ),
      ),
    );
  }

  Widget _results(BuildContext context, List<Tune> tunes) {
    final theme = Theme.of(context);
    if (tunes.isEmpty) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              _rhythm == Rhythm.any ? 'No tunes found' : 'No tunes found in ${_rhythm.label.toLowerCase()}',
              style: theme.textTheme.titleMedium,
            ),
            // The filter is remembered, so it's easy to forget
            if (_books.isNotEmpty)
              TextButton(
                onPressed: () {
                  saveBooks(widget.services, const {});
                  setState(() => _books = const {});
                  _searchAgain();
                },
                child: const Text('Search all tune books'),
              ),
          ],
        ),
      );
    }
    final notes = _notes;
    return ListView.builder(
      padding: const EdgeInsets.only(bottom: 88),
      itemCount: tunes.length + (notes == null ? 0 : 1),
      itemBuilder: (context, i) {
        if (notes != null) {
          if (i == 0) {
            return Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
              child: Text(
                'Heard $notes',
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
              ),
            );
          }
          i--;
        }
        final tune = tunes[i];
        return ListTile(
          title: Text(tune.title),
          subtitle: Text([if (tune.altTitle.isNotEmpty) tune.altTitle, tune.details].join('\n')),
          trailing: tune.match == null
              ? null
              : Text('${(tune.match! * 100).round()}%', style: theme.textTheme.titleMedium),
          onTap: () => Navigator.of(context).push(
            MaterialPageRoute<void>(builder: (_) => TunePage(services: widget.services, tune: tune)),
          ),
        );
      },
    );
  }
}

class _RecordButton extends StatelessWidget {
  const _RecordButton({
    required this.activity,
    required this.progress,
    required this.level,
    required this.onPressed,
  });
  final _Activity activity;
  final double progress;
  final double level;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final recording = activity == _Activity.recording;
    return SizedBox.square(
      dimension: 220,
      child: Stack(
        alignment: Alignment.center,
        children: [
          if (recording)
            // Follows the microphone, to show that it can hear
            Container(
              width: 168 + 44 * math.sqrt(level.clamp(0, 1)),
              height: 168 + 44 * math.sqrt(level.clamp(0, 1)),
              decoration: BoxDecoration(color: colors.primaryContainer, shape: BoxShape.circle),
            ),
          if (activity != _Activity.idle)
            SizedBox.square(
              dimension: 214,
              child: CircularProgressIndicator(
                value: recording ? progress.clamp(0, 1) : null,
                strokeWidth: 6,
              ),
            ),
          SizedBox.square(
            dimension: 160,
            child: FilledButton(
              style: FilledButton.styleFrom(shape: const CircleBorder(), padding: EdgeInsets.zero),
              onPressed: onPressed,
              child: Icon(
                recording ? Icons.search : Icons.mic,
                size: 72,
                semanticLabel: recording ? 'Search now' : 'Record',
              ),
            ),
          ),
        ],
      ),
    );
  }
}
