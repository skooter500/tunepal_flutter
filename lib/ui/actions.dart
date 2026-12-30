// Things several pages do with tunes.
import 'package:material_ui/material_ui.dart';

import '../core/my_tunes.dart';
import '../core/sharing.dart';
import '../core/tune.dart';

/// Shares from the button that [context] belongs to.
Future<void> share(
  BuildContext context,
  List<Tune> tunes,
  String name, {
  bool isSet = false,
}) async {
  final messenger = ScaffoldMessenger.of(context);
  final box = context.findRenderObject() as RenderBox?;
  try {
    await shareTunes(
      tunes,
      name: name,
      isSet: isSet,
      origin: box == null ? null : box.localToGlobal(Offset.zero) & box.size,
    );
  } catch (error) {
    messenger.showSnackBar(SnackBar(content: Text('Couldn\'t share: $error')));
  }
}

Future<void> saveAs(
  BuildContext context,
  List<Tune> tunes,
  String name, {
  bool isSet = false,
}) async {
  final messenger = ScaffoldMessenger.of(context);
  try {
    final path = await saveTunes(tunes, name: name, isSet: isSet);
    if (path != null) messenger.showSnackBar(SnackBar(content: Text('Saved to $path')));
  } catch (error) {
    messenger.showSnackBar(SnackBar(content: Text('Couldn\'t save: $error')));
  }
}

/// Removes a tune, with a chance to undo it.
void removeTune(ScaffoldMessengerState messenger, MyTunes myTunes, Tune tune) {
  final saved = myTunes.find(tune.tunepalId);
  if (saved == null) return;
  final position = myTunes.remove(saved);
  messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        content: Text('Removed ${tune.title}'),
        // Snack bars with an action otherwise stay until dismissed
        persist: false,
        action: SnackBarAction(
          label: 'Undo',
          onPressed: () => myTunes.add([saved], position: position),
        ),
      ),
    );
}
