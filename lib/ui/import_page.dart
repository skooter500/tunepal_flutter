import 'package:material_ui/material_ui.dart';

import '../core/tune.dart';
import '../main.dart';
import 'tune_page.dart';

/// Shows the tunes from an ABC file: straight to the score if there's just one.
void openTunes(BuildContext context, Services services, List<Tune> opened) {
  final tunes = services.myTunes.separate(opened);
  if (tunes.isEmpty) {
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('There are no ABC tunes in that file.')),
    );
    return;
  }
  Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => tunes.length == 1
          ? TunePage(services: services, tune: tunes.single)
          : ImportPage(services: services, tunes: tunes),
    ),
  );
}

class ImportPage extends StatelessWidget {
  const ImportPage({super.key, required this.services, required this.tunes});
  final Services services;
  final List<Tune> tunes;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: services.myTunes,
    builder: (context, _) {
      final saved = {for (final tune in services.myTunes.tunes) tune.tunepalId};
      final fresh = tunes.where((tune) => !saved.contains(tune.tunepalId)).length;
      return Scaffold(
        appBar: AppBar(title: Text('${tunes.length} tunes')),
        body: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 720),
            child: ListView.builder(
              padding: const EdgeInsets.only(bottom: 88),
              itemCount: tunes.length,
              itemBuilder: (context, i) => ListTile(
                title: Text(tunes[i].title),
                subtitle: tunes[i].details.isEmpty ? null : Text(tunes[i].details),
                trailing: saved.contains(tunes[i].tunepalId)
                    ? const Icon(Icons.bookmark, semanticLabel: 'In My Tunes')
                    : null,
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => TunePage(services: services, tune: tunes[i]),
                  ),
                ),
              ),
            ),
          ),
        ),
        floatingActionButton: fresh == 0
            ? null
            : FloatingActionButton.extended(
                onPressed: () {
                  final added = services.myTunes.add(tunes);
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(content: Text('Added $added to My Tunes')),
                  );
                },
                icon: const Icon(Icons.bookmark_add_outlined),
                label: Text(fresh == tunes.length ? 'Add all' : 'Add the other $fresh'),
              ),
      );
    },
  );
}
