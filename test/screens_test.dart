// Drives the real app at phone and desktop sizes. Set SCREENSHOTS to a folder
// to keep what each screen looks like.
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tunepal/core/library.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:tunepal/core/abc.dart';
import 'package:tunepal/core/my_tunes.dart';
import 'package:tunepal/core/score.dart';
import 'package:tunepal/ui/book_filter.dart';
import 'package:tunepal/ui/import_page.dart';
import 'package:tunepal/ui/shell.dart';
import 'package:tunepal/main.dart';
import 'package:tunepal/ui/score_view.dart';

Future<void> _font(String family, String path) async {
  if (!File(path).existsSync()) return;
  final bytes = File(path).readAsBytesSync();
  await (FontLoader(family)..addFont(Future.value(ByteData.sublistView(bytes)))).load();
}

void main() {
  final folder = Platform.environment['SCREENSHOTS'];
  final shot = GlobalKey();
  late Services services;

  setUp(() => services.myTunes.removeAll());

  Future<void> start(WidgetTester tester, Size size) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = size;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      RepaintBoundary(key: shot, child: TunepalApp(services: Future.value(services))),
    );
    await tester.pumpAndSettle();
  }

  // Scores are engraved on another isolate, which takes real time
  Future<void> waitFor(WidgetTester tester, Finder finder) async {
    for (var i = 0; i < 40 && finder.evaluate().isEmpty; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(finder, findsOneWidget);
    await tester.pump(const Duration(seconds: 1));
  }

  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    const system = '/usr/share/fonts/truetype/dejavu';
    await _font('abc2svg', 'assets/fonts/abc2svg.ttf');
    await _font('serif', '$system/DejaVuSerif.ttf');
    await _font('sans-serif', '$system/DejaVuSans.ttf');
    await _font('Roboto', '$system/DejaVuSans.ttf');
    final cache = File(Platform.resolvedExecutable).parent.parent.parent.parent;
    await _font('MaterialIcons', '${cache.path}/artifacts/material_fonts/MaterialIcons-Regular.otf');
    SharedPreferences.setMockInitialValues({});
    services = Services(
      await TuneLibrary.openFile('assets/data/tunes.db'),
      MyTunes(sqlite3.openInMemory()),
      ScoreEngraver([
        File('assets/js/abc2svg.js').readAsStringSync(),
        File('assets/js/playback.js').readAsStringSync(),
        File('assets/js/ornaments.js').readAsStringSync(),
      ]),
      Future.value(Uint8List(0)),
      await SharedPreferences.getInstance(),
    );
  });

  Future<void> capture(WidgetTester tester, String name) async {
    if (folder == null) return;
    await tester.runAsync(() async {
      final boundary = shot.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      final image = await boundary.toImage(pixelRatio: 1.5);
      final png = await image.toByteData(format: ui.ImageByteFormat.png);
      File('$folder/$name.png').writeAsBytesSync(png!.buffer.asUint8List());
    });
  }

  for (final (name, size) in [('phone', const Size(390, 780)), ('desktop', const Size(1100, 760))]) {
    testWidgets('title search to score on a $name', (tester) async {
      await start(tester, size);
      expect(find.text('Play a tune to find it'), findsOneWidget);
      await capture(tester, '$name-home');

      await tester.enterText(find.byType(TextField), 'banish misf');
      await tester.pumpAndSettle();
      await capture(tester, '$name-results');

      await tester.tap(find.byType(ListTile).first);
      await waitFor(tester, find.byType(ScoreView));
      await capture(tester, '$name-score');

      // Without a SoundFont, Play goes as far as the synth but makes no noise
      await tester.tap(find.byTooltip('Play'));
      final failure = find.text('Couldn\'t make the sound for this tune.');
      await waitFor(tester, failure);
      expect(find.byTooltip('Play'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('follows the score, and leaves it be after a scroll', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 420);
    addTearDown(tester.view.reset);
    final through = ValueNotifier<double?>(null);
    final tune = services.library.searchTitles('banish misf').first;
    await tester.pumpWidget(
      RepaintBoundary(
        key: shot,
        child: MaterialApp(
          home: ScoreSheet(
            engraver: services.engraver,
            notation: services.library.withNotation(tune).notation!,
            through: through,
            onError: (_) => const Text('error'),
          ),
        ),
      ),
    );
    await waitFor(tester, find.byType(ScoreView));
    double scrolled() => tester.state<ScrollableState>(find.byType(Scrollable)).position.pixels;
    Future<void> goTo(double place) async {
      through.value = place;
      await tester.pumpAndSettle();
    }

    await goTo(0.01);
    expect(scrolled(), lessThan(120));
    await goTo(0.62);
    await capture(tester, 'phone-following');
    final middle = scrolled();
    await goTo(0.99);
    expect(scrolled(), greaterThan(middle));
    final end = scrolled();

    await tester.dragFrom(const Offset(200, 200), const Offset(0, 100));
    await tester.pumpAndSettle();
    final chosen = scrolled();
    expect(chosen, lessThan(end));
    await goTo(0.01);
    expect(scrolled(), chosen);
    await tester.pump(const Duration(seconds: 5));
    await goTo(0.02);
    expect(scrolled(), lessThan(120));
    expect(tester.takeException(), isNull);
  });

  testWidgets('saves, edits, removes and restores a tune', (tester) async {
    await start(tester, const Size(390, 780));
    await tester.tap(find.text('My Tunes'));
    await tester.pumpAndSettle();
    expect(find.text('No tunes yet'), findsOneWidget);
    await capture(tester, 'phone-empty');

    await tester.tap(find.text('Find'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).first, 'cooleys');
    await tester.pumpAndSettle();
    await tester.tap(find.byType(ListTile).first);
    await waitFor(tester, find.byType(ScoreView));
    await tester.tap(find.byTooltip('Add to My Tunes'));
    await tester.pump();
    expect(services.myTunes.tunes.single.title, "Cooley's");
    expect(find.byTooltip('Remove from My Tunes'), findsOneWidget);

    await tester.tap(find.byTooltip('Show menu'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Edit'));
    await tester.pumpAndSettle();
    final field = find.byType(TextField).last;
    final abc = tester.widget<TextField>(field).controller!.text;
    await tester.enterText(field, abc.replaceFirst("T:", 'T:My ').replaceFirst('T: ', 'T:My '));
    await tester.pump(const Duration(seconds: 1));
    await waitFor(tester, find.byType(ScoreView));
    await capture(tester, 'phone-edit');
    await tester.tap(find.text('Save'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(services.myTunes.tunes.single.title, startsWith('My '));
    await waitFor(tester, find.byType(ScoreView));

    services.myTunes.add(parseAbc('X:1\nT:Second\nR:jig\nM:6/8\nK:G\nGAB c2d|\n\nX:2\nT:Third\nK:D\nDEF|'));
    await tester.pageBack();
    await tester.pumpAndSettle();
    await tester.tap(find.text('My Tunes'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Star').last);
    await tester.pumpAndSettle();
    expect(services.myTunes.tunes.first.title, startsWith('My '));
    expect(find.byTooltip('Remove star'), findsOneWidget);
    await capture(tester, 'phone-mytunes');

    await tester.tap(find.byTooltip('Remove').at(2));
    await tester.pumpAndSettle();
    expect(services.myTunes.tunes.map((t) => t.title), isNot(contains('Third')));
    await tester.tap(find.text('Undo'));
    await tester.pumpAndSettle();
    expect(services.myTunes.tunes[2].title, 'Third');
    expect(tester.takeException(), isNull);
  });

  testWidgets('searches only the chosen tune books, and remembers them', (tester) async {
    addTearDown(() => services.preferences.remove('books'));
    await start(tester, const Size(390, 780));
    await capture(tester, 'phone-find');
    await tester.enterText(find.byType(TextField), 'banish misf');
    await tester.pumpAndSettle();
    expect(find.textContaining('thesession.org'), findsWidgets);

    await tester.tap(find.text('All books'));
    await tester.pumpAndSettle();
    final book = find.text("O'Neill's 1001");
    await tester.scrollUntilVisible(book, 300, scrollable: find.byType(Scrollable).hitTestable().last);
    await tester.pumpAndSettle();
    await tester.tap(book);
    await tester.pumpAndSettle();
    await capture(tester, 'phone-filter');
    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();
    expect(find.textContaining('thesession.org'), findsNothing);
    expect(find.text('Banish misfortune'), findsOneWidget);
    await capture(tester, 'phone-filtered');
    expect(savedBooks(services), {3});

    await tester.enterText(find.byType(TextField), 'zzz');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Search all tune books'));
    await tester.pumpAndSettle();
    expect(find.text('All books'), findsOneWidget);
    expect(savedBooks(services), isEmpty);
    expect(tester.takeException(), isNull);
  });

  testWidgets('browses a tune book', (tester) async {
    await start(tester, const Size(390, 780));
    await tester.tap(find.text('Tune Books'));
    await tester.pumpAndSettle();
    await capture(tester, 'phone-books');
    await tester.scrollUntilVisible(
      find.text('thesession.org'), 300,
      scrollable: find.byType(Scrollable).hitTestable().first,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('thesession.org'));
    await tester.pumpAndSettle();
    await waitFor(tester, find.text('M'));
    expect(find.text('54,717 tunes'), findsWidgets);
    await tester.tap(find.text('M'));
    await tester.pumpAndSettle();
    final top = find.descendant(of: find.byType(ListTile), matching: find.byType(Text));
    expect(tester.widget<Text>(top.hitTestable().first).data, startsWith('M'));
    await capture(tester, 'phone-book');

    await tester.enterText(find.byType(TextField).hitTestable(), 'morrisons');
    await waitFor(tester, find.byTooltip('Clear').hitTestable());
    for (var i = 0; i < 40 && find.text('54,717 tunes').hitTestable().evaluate().isNotEmpty; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
      await tester.pump();
    }
    await tester.pumpAndSettle();
    await tester.tap(find.textContaining('Morrison').hitTestable().first);
    await waitFor(tester, find.byType(ScoreView));
    expect(tester.takeException(), isNull);
  });

  testWidgets('makes a set, and opens a shared one', (tester) async {
    await start(tester, const Size(390, 780));
    await tester.enterText(find.byType(TextField).first, 'cooleys');
    await tester.pumpAndSettle();
    await tester.tap(find.byType(ListTile).first);
    await waitFor(tester, find.byType(ScoreView));
    await tester.tap(find.byTooltip('Show menu'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Add to set'));
    await tester.pumpAndSettle();
    expect(find.text("Cooley's set"), findsOneWidget);
    await tester.enterText(find.byType(TextField).last, 'Friday reels');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(services.myTunes.sets.single.tunes.single.title, "Cooley's");

    // A set that has the tune can't take it again
    await tester.tap(find.byTooltip('Show menu'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Add to set'));
    await tester.pumpAndSettle();
    expect(find.text('Already in this set'), findsOneWidget);
    await capture(tester, 'phone-addtoset');
    await tester.tapAt(const Offset(200, 60));
    await tester.pumpAndSettle();

    await tester.pageBack();
    await tester.pumpAndSettle();
    await tester.tap(find.text('My Tunes'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Sets'));
    await tester.pumpAndSettle();
    await capture(tester, 'phone-sets');
    await tester.tap(find.text('Friday reels'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Add tunes'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).hitTestable(), 'wise maid');
    await tester.pumpAndSettle();
    await tester.tap(find.byType(ListTile).hitTestable().first);
    await tester.pumpAndSettle();
    await capture(tester, 'phone-pick');
    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();
    final set = services.myTunes.sets.single;
    expect(set.tunes, hasLength(2));
    expect(find.text('3× each'), findsOneWidget);
    await tester.tap(find.text('3× each'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Each tune 2 times'));
    await tester.pumpAndSettle();
    expect(find.text('2× each'), findsOneWidget);
    await capture(tester, 'phone-set');
    // Without a SoundFont there's no sound to play
    await tester.tap(find.byTooltip('Play'));
    await waitFor(tester, find.text('Couldn\'t make the sound for this set.'));
    expect(find.byTooltip('Play'), findsOneWidget);

    await tester.tap(find.byTooltip('Remove').first);
    await tester.pumpAndSettle();
    expect(services.myTunes.sets.single.tunes, hasLength(1));
    await tester.tap(find.text('Undo'));
    await tester.pumpAndSettle();
    expect(services.myTunes.sets.single.tunes.map((t) => t.title), set.tunes.map((t) => t.title));

    await tester.tap(find.byTooltip('Show menu'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete set'));
    await tester.pumpAndSettle();
    expect(services.myTunes.sets, isEmpty);

    openTunes(
      tester.element(find.byType(Shell)),
      services,
      readAbcFile(writeAbc(set.tunes, DateTime(2026), setName: set.name)),
    );
    await tester.pumpAndSettle();
    await capture(tester, 'phone-openset');
    await tester.tap(find.text('Save set'));
    await tester.pumpAndSettle();
    expect(services.myTunes.sets.single.name, 'Friday reels');
    expect(services.myTunes.sets.single.tunes, hasLength(2));
    expect(find.text('Add tunes'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
