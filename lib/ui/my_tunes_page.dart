import 'package:material_ui/material_ui.dart';

import '../core/library.dart';
import '../core/sharing.dart';
import '../core/tune.dart';
import '../main.dart';
import 'actions.dart';
import 'edit_page.dart';
import 'import_page.dart';
import 'tune_page.dart';

class MyTunesPage extends StatefulWidget {
  const MyTunesPage({super.key, required this.services});
  final Services services;

  @override
  State<MyTunesPage> createState() => _MyTunesPageState();
}

class _MyTunesPageState extends State<MyTunesPage> {
  final _query = TextEditingController();
  final _menu = GlobalKey();
  var _starredOnly = false;

  static const _shareName = 'My Tunes';

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  Future<void> _create() async {
    final created = await Navigator.of(context).push(
      MaterialPageRoute<Tune>(builder: (_) => EditPage(services: widget.services)),
    );
    if (created != null && mounted) _open(created);
  }

  Future<void> _import() async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      final file = await openAbcFile();
      if (file != null && mounted) openTunes(context, widget.services, file);
    } catch (error) {
      messenger.showSnackBar(SnackBar(content: Text('Couldn\'t open that file: $error')));
    }
  }

  Future<void> _removeAll() async {
    final count = widget.services.myTunes.tunes.length;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(count == 1 ? 'Remove your tune?' : 'Remove all $count tunes?'),
        content: const Text('This can\'t be undone. You can share them first to keep a copy.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Remove all')),
        ],
      ),
    );
    if (confirmed ?? false) widget.services.myTunes.removeAll();
  }

  void _open(Tune tune) => Navigator.of(context).push(
    MaterialPageRoute<void>(builder: (_) => TunePage(services: widget.services, tune: tune)),
  );

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.services.myTunes,
    builder: (context, _) {
      final all = widget.services.myTunes.tunes;
      final query = foldTitle(_query.text.trim());
      final shown = [
        for (final tune in all)
          if ((!_starredOnly || tune.starred) &&
              foldTitle('${tune.title}\n${tune.altTitle}').contains(query))
            tune,
      ];
      return Scaffold(
        body: SafeArea(
          bottom: false,
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 720),
              child: Column(
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 12, 4, 4),
                    child: Row(
                      children: [
                        Expanded(
                          child: SearchBar(
                            controller: _query,
                            hintText: 'Search My Tunes',
                            elevation: const WidgetStatePropertyAll(0),
                            leading: const Padding(
                              padding: EdgeInsets.symmetric(horizontal: 8),
                              child: Icon(Icons.search),
                            ),
                            trailing: [
                              if (_query.text.isNotEmpty)
                                IconButton(
                                  tooltip: 'Clear',
                                  onPressed: () => setState(_query.clear),
                                  icon: const Icon(Icons.close),
                                ),
                              IconButton(
                                tooltip: _starredOnly ? 'Show all' : 'Show starred',
                                isSelected: _starredOnly,
                                onPressed: () => setState(() => _starredOnly = !_starredOnly),
                                icon: const Icon(Icons.star_outline),
                                selectedIcon: Icon(Icons.star, color: Theme.of(context).colorScheme.primary),
                              ),
                            ],
                            onChanged: (_) => setState(() {}),
                          ),
                        ),
                        _actions(all),
                      ],
                    ),
                  ),
                  Expanded(child: _list(context, all, shown)),
                ],
              ),
            ),
          ),
        ),
      );
    },
  );

  Widget _actions(List<Tune> all) => PopupMenuButton<VoidCallback>(
    key: _menu,
    onSelected: (action) => action(),
    itemBuilder: (_) => [
      PopupMenuItem(value: _create, child: const Text('New tune')),
      PopupMenuItem(value: _import, child: const Text('Open ABC file')),
      if (canShare)
        PopupMenuItem(
          enabled: all.isNotEmpty,
          value: () => share(_menu.currentContext!, all, _shareName),
          child: const Text('Share all'),
        ),
      if (canSaveFiles)
        PopupMenuItem(
          enabled: all.isNotEmpty,
          value: () => saveAs(context, all, _shareName),
          child: const Text('Save all as ABC file'),
        ),
      PopupMenuItem(enabled: all.isNotEmpty, value: _removeAll, child: const Text('Remove all')),
    ],
  );

  Widget _list(BuildContext context, List<Tune> all, List<Tune> shown) {
    final theme = Theme.of(context);
    if (all.isEmpty) {
      return Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(32),
          child: Column(
            children: [
              Text('No tunes yet', style: theme.textTheme.headlineSmall),
              const SizedBox(height: 8),
              const Text(
                'Find a tune and tap the bookmark to keep it here.',
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 16),
              TextButton.icon(
                onPressed: _import,
                icon: const Icon(Icons.file_open_outlined),
                label: const Text('Open ABC file'),
              ),
              TextButton.icon(
                onPressed: _create,
                icon: const Icon(Icons.add),
                label: const Text('New tune'),
              ),
            ],
          ),
        ),
      );
    }
    if (shown.isEmpty) {
      return Center(child: Text('No tunes found', style: theme.textTheme.titleMedium));
    }
    // Places only mean something in the full list
    final canReorder = shown.length == all.length && all.length > 1;
    return ReorderableListView.builder(
      buildDefaultDragHandles: false,
      padding: const EdgeInsets.only(bottom: 16),
      itemCount: shown.length,
      onReorderItem: widget.services.myTunes.move,
      itemBuilder: (context, i) {
        final tune = shown[i];
        return ListTile(
          key: ValueKey(tune.savedId),
          contentPadding: const EdgeInsets.only(left: 4, right: 8),
          leading: IconButton(
            tooltip: tune.starred ? 'Remove star' : 'Star',
            isSelected: tune.starred,
            onPressed: () => widget.services.myTunes.setStarred(tune, !tune.starred),
            icon: const Icon(Icons.star_outline),
            selectedIcon: Icon(Icons.star, color: Theme.of(context).colorScheme.primary),
          ),
          title: Text(tune.title),
          subtitle: tune.details.isEmpty ? null : Text(tune.details),
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              IconButton(
                tooltip: 'Remove',
                onPressed: () => removeTune(ScaffoldMessenger.of(context), widget.services.myTunes, tune),
                icon: const Icon(Icons.delete_outline),
              ),
              if (canReorder)
                ReorderableDragStartListener(
                  index: i,
                  child: const Padding(
                    padding: EdgeInsets.all(12),
                    child: Icon(Icons.drag_handle, semanticLabel: 'Move'),
                  ),
                ),
            ],
          ),
          onTap: () => _open(tune),
        );
      },
    );
  }
}
