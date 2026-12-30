import 'package:material_ui/material_ui.dart';

import '../core/library.dart';
import '../main.dart';
import 'books_page.dart' show tuneCount;

/// The ids of the tune books the player last chose to search, or none for all.
Set<int> savedBooks(Services services) {
  final known = {for (final book in services.library.books) book.id};
  return {
    for (final id in services.preferences.getStringList('books') ?? const <String>[]) ?int.tryParse(id),
  }.intersection(known);
}

void saveBooks(Services services, Set<int> books) =>
    services.preferences.setStringList('books', [for (final id in books) '$id']);

/// Lets the player choose which tune books to search, starting from [books].
Future<Set<int>> chooseBooks(BuildContext context, Services services, Set<int> books) async {
  var chosen = books;
  await showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    useSafeArea: true,
    constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.85, maxWidth: 640),
    builder: (_) => _BookPicker(
      books: services.library.books,
      chosen: books,
      onChanged: (books) {
        chosen = books;
        saveBooks(services, books);
      },
    ),
  );
  return chosen;
}

/// Shows which tune books are searched.
class BookFilterChip extends StatelessWidget {
  const BookFilterChip({super.key, required this.library, required this.books, required this.onPressed});
  final TuneLibrary library;
  final Set<int> books;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => ActionChip(
    tooltip: 'Tune books to search',
    backgroundColor: books.isEmpty ? null : Theme.of(context).colorScheme.primaryContainer,
    label: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 200),
          child: Text(
            switch (books.length) {
              0 => 'All books',
              1 => library.books.firstWhere((book) => book.id == books.single).name,
              final count => '$count books',
            },
            overflow: TextOverflow.ellipsis,
          ),
        ),
        const Icon(Icons.arrow_drop_down, size: 18),
      ],
    ),
    onPressed: onPressed,
  );
}

class _BookPicker extends StatefulWidget {
  const _BookPicker({required this.books, required this.chosen, required this.onChanged});
  final List<TuneBook> books;
  final Set<int> chosen;
  final ValueChanged<Set<int>> onChanged;

  @override
  State<_BookPicker> createState() => _BookPickerState();
}

class _BookPickerState extends State<_BookPicker> {
  late var _chosen = widget.chosen;

  void _choose(Set<int> books) {
    setState(() => _chosen = books);
    widget.onChanged(books);
  }

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(24, 0, 12, 8),
        child: Row(
          children: [
            Expanded(child: Text('Search in', style: Theme.of(context).textTheme.titleLarge)),
            TextButton(onPressed: () => Navigator.pop(context), child: const Text('Done')),
          ],
        ),
      ),
      Flexible(
        child: ListView(
          children: [
            CheckboxListTile(
              title: const Text('All tune books'),
              value: _chosen.isEmpty,
              // Always leaves something to search: choosing a book turns this off
              onChanged: (_) => _choose(const {}),
            ),
            const Divider(height: 1),
            for (final book in widget.books)
              CheckboxListTile(
                title: Text(book.name),
                subtitle: Text(tuneCount(book.count)),
                value: _chosen.contains(book.id),
                onChanged: (on) => _choose(on! ? {..._chosen, book.id} : ({..._chosen}..remove(book.id))),
              ),
          ],
        ),
      ),
    ],
  );
}
