import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../core/library.dart';
import '../main.dart';
import 'choice.dart';
import 'tune_page.dart';

String tuneCount(int count) {
  final digits = '$count'.replaceAllMapped(RegExp(r'\B(?=(\d{3})+$)'), (_) => ',');
  return count == 1 ? '1 tune' : '$digits tunes';
}

/// All the tune books.
class BooksPage extends StatelessWidget {
  const BooksPage({super.key, required this.services});
  final Services services;

  @override
  Widget build(BuildContext context) {
    final books = services.library.books;
    return Scaffold(
      appBar: AppBar(title: const Text('Tune Books')),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 720),
          child: ListView.builder(
            padding: const EdgeInsets.only(bottom: 16),
            itemCount: books.length,
            itemBuilder: (context, i) => ListTile(
              title: Text(books[i].name),
              subtitle: Text(tuneCount(books[i].count)),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => BookPage(services: services, book: books[i]),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The tunes in one book.
class BookPage extends StatefulWidget {
  const BookPage({super.key, required this.services, required this.book});
  final Services services;
  final TuneBook book;

  @override
  State<BookPage> createState() => _BookPageState();
}

class _BookPageState extends State<BookPage> {
  final _query = TextEditingController();
  final _scroll = ScrollController();
  var _rhythm = Rhythm.any;
  var _byTitle = true;
  BookTunes? _found;
  var _request = 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _query.dispose();
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final request = ++_request;
    final found = await widget.services.library.browse(
      widget.book,
      query: _query.text,
      rhythm: _rhythm,
      byTitle: _byTitle,
    );
    // Typing on can start another search before this one finishes
    if (!mounted || request != _request) return;
    if (_scroll.hasClients) _scroll.jumpTo(0);
    setState(() => _found = found);
  }

  @override
  Widget build(BuildContext context) {
    final found = _found;
    return Scaffold(
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(widget.book.name, overflow: TextOverflow.ellipsis, style: Theme.of(context).textTheme.titleMedium),
            Text(
              tuneCount(found?.ids.length ?? widget.book.count),
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ],
        ),
      ),
      body: SafeArea(
        top: false,
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 720),
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
                  child: SearchBar(
                    controller: _query,
                    hintText: 'Search this book',
                    elevation: const WidgetStatePropertyAll(0),
                    leading: const Padding(
                      padding: EdgeInsets.symmetric(horizontal: 8),
                      child: Icon(Icons.search),
                    ),
                    trailing: [
                      ListenableBuilder(
                        listenable: _query,
                        builder: (context, _) => _query.text.isEmpty
                            ? const SizedBox()
                            : IconButton(
                                tooltip: 'Clear',
                                onPressed: () {
                                  _query.clear();
                                  _load();
                                },
                                icon: const Icon(Icons.close),
                              ),
                      ),
                    ],
                    onChanged: (_) => _load(),
                  ),
                ),
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
                  child: Row(
                    spacing: 8,
                    children: [
                      Choice(
                        label: _byTitle ? 'A to Z' : 'Book order',
                        tooltip: 'Order',
                        value: _byTitle,
                        options: const {true: 'A to Z', false: 'Book order'},
                        onSelected: (byTitle) {
                          setState(() => _byTitle = byTitle);
                          _load();
                        },
                      ),
                      Choice(
                        label: _rhythm.label,
                        tooltip: 'Rhythm',
                        value: _rhythm,
                        options: {for (final rhythm in Rhythm.values) rhythm: rhythm.label},
                        onSelected: (rhythm) {
                          setState(() => _rhythm = rhythm);
                          _load();
                        },
                      ),
                    ],
                  ),
                ),
                Expanded(child: found == null ? const SizedBox() : _list(context, found)),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _list(BuildContext context, BookTunes found) {
    if (found.ids.isEmpty) {
      return Center(child: Text('No tunes found', style: Theme.of(context).textTheme.titleMedium));
    }
    // The same for every row, so that a letter can be jumped to
    final extent = math.max(72.0, 24 + MediaQuery.textScalerOf(context).scale(48));
    return LayoutBuilder(
      builder: (context, constraints) {
        final showLetters = found.ids.length > 50 && found.letters.length > 1 && constraints.maxHeight > 320;
        final list = ListView.builder(
          controller: _scroll,
          itemExtent: extent,
          itemCount: found.ids.length,
          itemBuilder: (context, i) {
            final tune = widget.services.library.tune(found.ids[i]);
            return ListTile(
              title: Text(tune.title, maxLines: 1, overflow: TextOverflow.ellipsis),
              subtitle: Text(tune.detailsInBook, maxLines: 1, overflow: TextOverflow.ellipsis),
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute<void>(builder: (_) => TunePage(services: widget.services, tune: tune)),
              ),
            );
          },
        );
        if (!showLetters) return Scrollbar(controller: _scroll, interactive: true, child: list);
        return Row(
          children: [
            Expanded(child: list),
            _Letters(
              letters: found.letters.keys.toList(),
              onLetter: (letter) => _scroll.jumpTo(
                math.min(found.letters[letter]! * extent, _scroll.position.maxScrollExtent),
              ),
            ),
          ],
        );
      },
    );
  }
}

/// The alphabet down the side of a list, to tap or drag along.
class _Letters extends StatefulWidget {
  const _Letters({required this.letters, required this.onLetter});
  final List<String> letters;
  final ValueChanged<String> onLetter;

  @override
  State<_Letters> createState() => _LettersState();
}

class _LettersState extends State<_Letters> {
  String? _touched;

  void _touch(double y, double height) {
    final i = (y / height * widget.letters.length).floor().clamp(0, widget.letters.length - 1);
    final letter = widget.letters[i];
    if (letter == _touched) return;
    setState(() => _touched = letter);
    widget.onLetter(letter);
  }

  void _release() => setState(() => _touched = null);

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return LayoutBuilder(
      builder: (context, constraints) {
        final height = constraints.maxHeight;
        final size = math.min(13.0, height / widget.letters.length * 0.75);
        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapDown: (details) => _touch(details.localPosition.dy, height),
          onTapUp: (_) => _release(),
          onVerticalDragStart: (details) => _touch(details.localPosition.dy, height),
          onVerticalDragUpdate: (details) => _touch(details.localPosition.dy, height),
          onVerticalDragEnd: (_) => _release(),
          onVerticalDragCancel: _release,
          child: SizedBox(
            width: 36,
            child: Column(
              children: [
                for (final letter in widget.letters)
                  Expanded(
                    child: Center(
                      child: Text(
                        letter,
                        textScaler: TextScaler.noScaling,
                        style: TextStyle(
                          fontSize: letter == _touched ? size * 1.4 : size,
                          height: 1,
                          fontWeight: FontWeight.w600,
                          color: letter == _touched ? colors.onSurface : colors.primary,
                        ),
                      ),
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
