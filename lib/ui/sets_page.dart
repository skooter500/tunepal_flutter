import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import '../core/instruments.dart';
import '../core/library.dart';
import '../core/microphone.dart';
import '../core/my_tunes.dart';
import '../core/native.dart' as native;
import '../core/set_player.dart';
import '../core/sharing.dart';
import '../core/tune.dart';
import '../main.dart';
import 'actions.dart';
import 'player_bar.dart';
import 'score_view.dart';
import 'tune_page.dart';

String _tunes(int count) => count == 1 ? '1 tune' : '$count tunes';

/// Asks which set to put [tune] in, which can be a new one.
Future<void> addToSet(BuildContext context, Services services, Tune tune) async {
  final messenger = ScaffoldMessenger.of(context);
  final myTunes = services.myTunes;
  void say(String message) => messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(message)));

  // 0 is for a new set
  final id = myTunes.sets.isEmpty
      ? 0
      : await showModalBottomSheet<int>(
          context: context,
          showDragHandle: true,
          isScrollControlled: true,
          constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.7, maxWidth: 640),
          builder: (context) => SafeArea(
            child: ListView(
              shrinkWrap: true,
              children: [
                ListTile(
                  leading: const Icon(Icons.add),
                  title: const Text('New set'),
                  onTap: () => Navigator.pop(context, 0),
                ),
                for (final set in myTunes.sets)
                  ListTile(
                    leading: const Icon(Icons.queue_music),
                    title: Text(set.name),
                    subtitle: Text(set.has(tune) ? 'Already in this set' : _tunes(set.tunes.length)),
                    enabled: !set.has(tune),
                    onTap: () => Navigator.pop(context, set.id),
                  ),
              ],
            ),
          ),
        );
  if (id == null || !context.mounted) return;
  if (id == 0) {
    final name = await _askName(context, title: 'New set', initial: '${tune.title} set');
    if (name == null) return;
    myTunes.createSet(name, [tune]);
    say('Added to $name');
  } else if (myTunes.findSet(id) case final set?) {
    myTunes.setTunes(id, [...set.tunes, tune]);
    say('Added to ${set.name}');
  }
}

Future<String?> _askName(BuildContext context, {required String title, String initial = ''}) =>
    showDialog<String>(
      context: context,
      builder: (_) => _NameDialog(title: title, initial: initial),
    );

class _NameDialog extends StatefulWidget {
  const _NameDialog({required this.title, required this.initial});
  final String title;
  final String initial;

  @override
  State<_NameDialog> createState() => _NameDialogState();
}

class _NameDialogState extends State<_NameDialog> {
  late final _name = TextEditingController(text: widget.initial)
    ..selection = TextSelection(baseOffset: 0, extentOffset: widget.initial.length);

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  void _save() {
    final name = _name.text.trim();
    if (name.isNotEmpty) Navigator.pop(context, name);
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(widget.title),
    content: TextField(
      controller: _name,
      autofocus: true,
      textCapitalization: TextCapitalization.sentences,
      decoration: const InputDecoration(labelText: 'Name'),
      onSubmitted: (_) => _save(),
    ),
    actions: [
      TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
      ListenableBuilder(
        listenable: _name,
        builder: (context, _) => FilledButton(
          onPressed: _name.text.trim().isEmpty ? null : _save,
          child: const Text('Save'),
        ),
      ),
    ],
  );
}

/// The player's sets.
class SetsPage extends StatelessWidget {
  const SetsPage({super.key, required this.services});
  final Services services;

  void _open(BuildContext context, int id) => Navigator.of(context).push(
    MaterialPageRoute<void>(builder: (_) => SetPage(services: services, id: id)),
  );

  Future<void> _create(BuildContext context) async {
    final name = await _askName(context, title: 'New set');
    if (name == null || !context.mounted) return;
    _open(context, services.myTunes.createSet(name));
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: services.myTunes,
    builder: (context, _) {
      final sets = services.myTunes.sets;
      return Scaffold(
        body: sets.isEmpty
            ? Center(
                child: Padding(
                  padding: const EdgeInsets.all(32),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text('No sets yet', style: Theme.of(context).textTheme.headlineSmall),
                      const SizedBox(height: 8),
                      const Text(
                        'Put tunes together to play one after another, and share them.',
                        textAlign: TextAlign.center,
                      ),
                    ],
                  ),
                ),
              )
            : Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 720),
                  child: ListView.builder(
                    padding: const EdgeInsets.only(top: 8, bottom: 88),
                    itemCount: sets.length,
                    itemBuilder: (context, i) => ListTile(
                      title: Text(sets[i].name),
                      subtitle: Text(
                        sets[i].tunes.isEmpty
                            ? 'No tunes yet'
                            : sets[i].tunes.map((tune) => tune.title).join(' / '),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: () => _open(context, sets[i].id),
                    ),
                  ),
                ),
              ),
        floatingActionButton: FloatingActionButton.extended(
          heroTag: null,
          onPressed: () => _create(context),
          icon: const Icon(Icons.add),
          label: const Text('New set'),
        ),
      );
    },
  );
}

/// The tunes in one set, in playing order.
class SetPage extends StatefulWidget {
  const SetPage({super.key, required this.services, required this.id});
  final Services services;
  final int id;

  @override
  State<SetPage> createState() => _SetPageState();
}

class _SetPageState extends State<SetPage> with WidgetsBindingObserver {
  Services get services => widget.services;
  int get id => widget.id;

  late final _sounds = SetSounds(services.engraver);
  late var _program = services.preferences.getInt('program') ?? instruments.keys.first;
  late var _repeats = services.preferences.getInt('setRepeats') ?? 3;
  late var _natural = services.preferences.getBool('natural') ?? true;
  var _speed = 1.0;
  var _playing = false;
  var _preparing = false;
  // Rises with each change, so that a slow result can tell it's stale
  var _request = 0;
  Timer? _ticker;

  // Which tunes these are for, and which of them can play
  List<Tune> _planned = const [];
  List<int> _parts = const [];
  var _timeline = const SetTimeline([], 1);
  SetPlace _place = setStart;
  // Through the whole set, and through the current tune
  final _progress = ValueNotifier<double?>(null);
  final _through = ValueNotifier<double?>(null);
  // The current tune's score takes the place of the list
  var _showScore = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    services.myTunes.addListener(_tunesChanged);
  }

  @override
  void dispose() {
    services.myTunes.removeListener(_tunesChanged);
    _progress.dispose();
    _through.dispose();
    WidgetsBinding.instance.removeObserver(this);
    _request++;
    _ticker?.cancel();
    native.playStop();
    keepAwake(false);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused && (_playing || _preparing)) _pause();
  }

  // A different set of tunes starts again from the top
  void _tunesChanged() {
    if (_planned.isEmpty) return;
    final tunes = services.myTunes.findSet(id)?.tunes ?? const [];
    if (listEquals(
      [for (final tune in tunes) tune.notation],
      [for (final tune in _planned) tune.notation],
    )) {
      return;
    }
    // Only this page's playing: a tune's page may be in front, with its own
    if (_playing || _preparing) _pause();
    setState(() {
      _planned = const [];
      _parts = const [];
      _timeline = const SetTimeline([], 1);
      _place = setStart;
      _showScore = false;
    });
    _moved();
  }

  void _say(String message) => ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(message)));

  Future<void> _play() async {
    final set = services.myTunes.findSet(id);
    if (set == null || set.tunes.isEmpty) return;
    final request = ++_request;
    final first = _planned.isEmpty;
    _planned = set.tunes;
    setState(() => _preparing = true);
    final soundFont = await services.soundFont;
    final sounds = await _sounds.make(set.tunes, soundFont, _speed, _program, natural: _natural);
    await preparePlayback();
    final made = [for (final sound in sounds) ?sound];
    if (!mounted || request != _request) {
      made.forEach(native.discardAudio);
      return;
    }
    if (made.isEmpty) {
      setState(() => _preparing = _playing = false);
      _say('Couldn\'t make the sound for this set.');
      return;
    }
    final silent = [
      for (final (i, sound) in sounds.indexed)
        if (sound == null) set.tunes[i].title,
    ];
    if (silent.isNotEmpty && first) _say('Skipping ${silent.join(', ')}, which can\'t be played');
    _parts = [
      for (final (i, sound) in sounds.indexed)
        if (sound != null) i,
    ];
    _timeline = SetTimeline([for (final sound in made) sound.loopFrames], _repeats);
    final error = native.playStart(made, repeats: _repeats, startFrame: _timeline.frameOf(_place));
    if (error != 0) {
      setState(() => _preparing = _playing = false);
      _say('Couldn\'t play: ${native.audioError(error)}');
      return;
    }
    keepAwake(true);
    _ticker?.cancel();
    _ticker = Timer.periodic(const Duration(milliseconds: 40), (_) => _tick());
    setState(() {
      _preparing = false;
      if (!_playing && _place == setStart) _showScore = services.preferences.getBool('setScore') ?? true;
      _playing = true;
    });
    _moved();
  }

  // Everything that shows the place in the set, apart from what only changes
  // between times through
  void _moved() {
    final total = _timeline.total;
    _progress.value = total == 0 ? null : _timeline.frameOf(_place) / total;
    _through.value = total == 0 ? null : _place.through;
  }

  void _tick() {
    final frame = native.playPosition();
    if (frame < _timeline.total) {
      final place = _timeline.placeAt(frame);
      if (place.part != _place.part || place.pass != _place.pass) {
        setState(() => _place = place);
      } else {
        _place = place;
      }
      _moved();
      return;
    }
    // Let the last note ring
    _ticker?.cancel();
    _ticker = Timer(const Duration(seconds: 1), () {
      _pause();
      setState(() {
        _place = setStart;
        _showScore = false;
      });
      _moved();
    });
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

  void _skipTo(int part) {
    // The old place would be put back while the sound is made
    _ticker?.cancel();
    setState(() => _place = (part: part, pass: 0, through: 0));
    _moved();
    _restartIfPlaying();
  }

  // The tune's page has a player of its own
  void _push(Widget page) {
    if (_playing || _preparing) _pause();
    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => page));
  }

  Widget _player(TuneSet set) => PlayerBar(
    progress: _progress,
    playing: _playing || _preparing,
    onPlay: _play,
    onPause: _pause,
    speed: _speed,
    onSpeed: (speed) => setState(() => _speed = speed),
    onSpeedChosen: _restartIfPlaying,
    natural: _natural,
    onNatural: (natural) {
      setState(() => _natural = natural);
      services.preferences.setBool('natural', natural);
      _restartIfPlaying();
    },
    program: _program,
    onProgram: (program) {
      setState(() => _program = program);
      services.preferences.setInt('program', program);
      _restartIfPlaying();
    },
    top: Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 8, 0),
      child: Row(
        children: [
          Expanded(
            child: Text(
              _preparing
                  ? 'Getting ready…'
                  : _parts.isEmpty
                  ? ''
                  : 'Time ${_place.pass + 1} of $_repeats',
            ),
          ),
          IconButton(
            tooltip: _showScore ? 'Show tunes' : 'Show score',
            onPressed: _parts.isEmpty
                ? null
                : () {
                    setState(() => _showScore = !_showScore);
                    services.preferences.setBool('setScore', _showScore);
                  },
            icon: Icon(_showScore ? Icons.format_list_numbered : Icons.music_note),
          ),
          IconButton(
            tooltip: 'Previous tune',
            onPressed: _parts.isEmpty || _preparing
                ? null
                // As music players do: back to the start, and then to the one before
                : () => _skipTo(
                    _place.part > 0 && _place.pass == 0 && _place.through < 0.1 ? _place.part - 1 : _place.part,
                  ),
            icon: const Icon(Icons.skip_previous),
          ),
          IconButton(
            tooltip: 'Next tune',
            onPressed: _place.part + 1 >= _parts.length || _preparing ? null : () => _skipTo(_place.part + 1),
            icon: const Icon(Icons.skip_next),
          ),
          PopupMenuButton<int>(
            tooltip: 'Times to play each tune',
            initialValue: _repeats,
            onSelected: (repeats) {
              setState(() {
                _repeats = repeats;
                if (_place.pass >= repeats) _place = (part: _place.part, pass: repeats - 1, through: _place.through);
                _timeline = SetTimeline(_timeline.lengths, repeats);
              });
              services.preferences.setInt('setRepeats', repeats);
              _restartIfPlaying();
            },
            itemBuilder: (_) => [
              for (var n = 1; n <= 5; n++)
                PopupMenuItem(value: n, child: Text(n == 1 ? 'Each tune once' : 'Each tune $n times')),
            ],
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Row(children: [Text('$_repeats× each'), const Icon(Icons.arrow_drop_up)]),
            ),
          ),
        ],
      ),
    ),
  );

  Future<void> _rename(BuildContext context, TuneSet set) async {
    final name = await _askName(context, title: 'Rename set', initial: set.name);
    if (name != null) services.myTunes.renameSet(id, name);
  }

  void _delete(BuildContext context, TuneSet set) {
    final messenger = ScaffoldMessenger.of(context);
    Navigator.of(context).pop();
    final position = services.myTunes.removeSet(set);
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text('Deleted ${set.name}'),
          persist: false,
          action: SnackBarAction(
            label: 'Undo',
            onPressed: () => services.myTunes.restoreSet(set, position),
          ),
        ),
      );
  }

  void _remove(BuildContext context, TuneSet set, int i) {
    final tune = set.tunes[i];
    services.myTunes.setTunes(id, [...set.tunes]..removeAt(i));
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text('Removed ${tune.title}'),
          persist: false,
          action: SnackBarAction(
            label: 'Undo',
            onPressed: () {
              // Whatever has happened to the set since
              final now = services.myTunes.findSet(id);
              if (now == null || now.has(tune)) return;
              services.myTunes.setTunes(id, [...now.tunes]..insert(i.clamp(0, now.tunes.length), tune));
            },
          ),
        ),
      );
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: services.myTunes,
    builder: (context, _) {
      final set = services.myTunes.findSet(id);
      // Just deleted, and on its way off the screen
      if (set == null) return const Scaffold();
      final theme = Theme.of(context);
      return Scaffold(
        appBar: AppBar(
          title: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(set.name, style: theme.textTheme.titleMedium, overflow: TextOverflow.ellipsis),
              Text(_tunes(set.tunes.length), style: theme.textTheme.bodySmall),
            ],
          ),
          actions: [
            if (canShare)
              Builder(
                builder: (context) => IconButton(
                  tooltip: 'Share set',
                  onPressed: set.tunes.isEmpty ? null : () => share(context, set.tunes, set.name, isSet: true),
                  icon: Icon(Icons.adaptive.share),
                ),
              ),
            PopupMenuButton<VoidCallback>(
              onSelected: (action) => action(),
              itemBuilder: (_) => [
                PopupMenuItem(value: () => _rename(context, set), child: const Text('Rename')),
                if (canSaveFiles)
                  PopupMenuItem(
                    enabled: set.tunes.isNotEmpty,
                    value: () => saveAs(context, set.tunes, set.name, isSet: true),
                    child: const Text('Save as ABC file'),
                  ),
                PopupMenuItem(value: () => _delete(context, set), child: const Text('Delete set')),
              ],
            ),
          ],
        ),
        body: set.tunes.isEmpty
            ? Center(child: Text('Add the first tune', style: theme.textTheme.titleMedium))
            : _showScore && _place.part < _parts.length
            ? _score(set.tunes[_parts[_place.part]])
            : Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 720),
                  child: ReorderableListView.builder(
                    buildDefaultDragHandles: false,
                    padding: const EdgeInsets.only(bottom: 88),
                    itemCount: set.tunes.length,
                    onReorderItem: (from, to) {
                      final order = [...set.tunes];
                      order.insert(to, order.removeAt(from));
                      services.myTunes.setTunes(id, order);
                    },
                    itemBuilder: (context, i) => _row(context, set, i),
                  ),
                ),
              ),
        floatingActionButton: _showScore ? null : FloatingActionButton.extended(
          onPressed: () => _push(_PickPage(services: services, id: id)),
          icon: const Icon(Icons.add),
          label: const Text('Add tunes'),
        ),
        bottomNavigationBar: set.tunes.isEmpty ? null : _player(set),
      );
    },
  );

  Widget _score(Tune tune) => ScoreSheet(
    engraver: services.engraver,
    notation: tune.notation!,
    through: _through,
    onError: (_) => Center(
      child: Text('${tune.title} can\'t be drawn as a score.', style: const TextStyle(color: inkColor)),
    ),
  );

  Widget _row(BuildContext context, TuneSet set, int i) {
    final tune = set.tunes[i];
    final current = _place.part < _parts.length && _parts[_place.part] == i;
    return ListTile(
      key: ValueKey(tune.tunepalId),
      selected: current,
      selectedTileColor: Theme.of(context).colorScheme.surfaceContainer,
      contentPadding: const EdgeInsets.only(left: 16, right: 8),
      leading: SizedBox(
        width: 24,
        child: current && _playing
            ? const Icon(Icons.volume_up, semanticLabel: 'Playing')
            : Text('${i + 1}', style: Theme.of(context).textTheme.titleMedium),
      ),
      title: Text(tune.title),
      subtitle: tune.details.isEmpty ? null : Text(tune.details),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          IconButton(
            tooltip: 'Remove',
            onPressed: () => _remove(context, set, i),
            icon: const Icon(Icons.delete_outline),
          ),
          if (set.tunes.length > 1)
            ReorderableDragStartListener(
              index: i,
              child: const Padding(
                padding: EdgeInsets.all(12),
                child: Icon(Icons.drag_handle, semanticLabel: 'Move'),
              ),
            ),
        ],
      ),
      onTap: () => _push(TunePage(services: services, tune: tune)),
    );
  }
}

/// Finds tunes to put in a set, from My Tunes and the collection.
class _PickPage extends StatefulWidget {
  const _PickPage({required this.services, required this.id});
  final Services services;
  final int id;

  @override
  State<_PickPage> createState() => _PickPageState();
}

class _PickPageState extends State<_PickPage> {
  final _query = TextEditingController();
  late var _found = _search();

  List<Tune> _search() {
    final query = foldTitle(_query.text.trim());
    final mine = [
      for (final tune in widget.services.myTunes.tunes)
        if (foldTitle('${tune.title}\n${tune.altTitle}').contains(query)) tune,
    ];
    final ids = {for (final tune in mine) tune.tunepalId};
    return [
      ...mine,
      for (final tune in widget.services.library.searchTitles(query))
        if (!ids.contains(tune.tunepalId)) tune,
    ];
  }

  void _toggle(TuneSet set, Tune tune) {
    widget.services.myTunes.setTunes(
      widget.id,
      set.has(tune)
          ? [
              for (final other in set.tunes)
                if (other.tunepalId != tune.tunepalId) other,
            ]
          : [...set.tunes, widget.services.library.withNotation(tune)],
    );
  }

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.services.myTunes,
    builder: (context, _) {
      final set = widget.services.myTunes.findSet(widget.id);
      if (set == null) return const Scaffold();
      return Scaffold(
        appBar: AppBar(
          title: Text('Add to ${set.name}', overflow: TextOverflow.ellipsis),
          actions: [
            TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Done')),
            const SizedBox(width: 8),
          ],
        ),
        body: SafeArea(
          top: false,
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 720),
              child: Column(
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
                    child: SearchBar(
                      controller: _query,
                      autoFocus: true,
                      hintText: 'Search by title',
                      elevation: const WidgetStatePropertyAll(0),
                      leading: const Padding(
                        padding: EdgeInsets.symmetric(horizontal: 8),
                        child: Icon(Icons.search),
                      ),
                      onChanged: (_) => setState(() => _found = _search()),
                    ),
                  ),
                  Expanded(
                    child: _found.isEmpty && _query.text.trim().isNotEmpty
                        ? Center(child: Text('No tunes found', style: Theme.of(context).textTheme.titleMedium))
                        : ListView.builder(
                            itemCount: _found.length,
                            itemBuilder: (context, i) {
                              final tune = _found[i], added = set.has(tune);
                              return ListTile(
                                title: Text(tune.title),
                                subtitle: tune.details.isEmpty ? null : Text(tune.details),
                                trailing: added
                                    ? Icon(
                                        Icons.check_circle,
                                        color: Theme.of(context).colorScheme.primary,
                                        semanticLabel: 'In the set',
                                      )
                                    : const Icon(Icons.add_circle_outline, semanticLabel: 'Add'),
                                onTap: () => _toggle(set, tune),
                              );
                            },
                          ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    },
  );
}
