import 'package:material_ui/material_ui.dart';

import '../core/abc.dart';
import '../core/sharing.dart';
import '../main.dart';
import 'books_page.dart';
import 'home_page.dart';
import 'import_page.dart';
import 'my_tunes_page.dart';
import 'sets_page.dart';

/// The main pages, along the bottom on phones and down the side on wide screens.
class Shell extends StatefulWidget {
  const Shell({super.key, required this.services});
  final Services services;

  @override
  State<Shell> createState() => _ShellState();
}

class _ShellState extends State<Shell> {
  var _tab = 0;

  static const _tabs = [
    (label: 'Find', icon: Icons.search, selected: Icons.search),
    (label: 'Tune Books', icon: Icons.menu_book_outlined, selected: Icons.menu_book),
    (label: 'My Tunes', icon: Icons.bookmarks_outlined, selected: Icons.bookmarks),
  ];

  @override
  void initState() {
    super.initState();
    AbcInbox.listen(_opened);
  }

  void _opened(AbcFile file) {
    if (mounted) openTunes(context, widget.services, file);
  }

  @override
  Widget build(BuildContext context) {
    final wide = MediaQuery.sizeOf(context).width >= 720;
    void select(int tab) {
      FocusScope.of(context).unfocus();
      setState(() => _tab = tab);
    }

    final pages = IndexedStack(
      index: _tab,
      children: [
        HomePage(services: widget.services, active: _tab == 0),
        BooksPage(services: widget.services),
        _Saved(services: widget.services),
      ],
    );
    return Scaffold(
      body: wide
          ? Row(
              children: [
                NavigationRail(
                  selectedIndex: _tab,
                  onDestinationSelected: select,
                  labelType: NavigationRailLabelType.all,
                  destinations: [
                    for (final tab in _tabs)
                      NavigationRailDestination(
                        icon: Icon(tab.icon),
                        selectedIcon: Icon(tab.selected),
                        label: Text(tab.label),
                      ),
                  ],
                ),
                Expanded(child: pages),
              ],
            )
          : pages,
      bottomNavigationBar: wide
          ? null
          : NavigationBar(
              selectedIndex: _tab,
              onDestinationSelected: select,
              destinations: [
                for (final tab in _tabs)
                  NavigationDestination(
                    icon: Icon(tab.icon),
                    selectedIcon: Icon(tab.selected),
                    label: tab.label,
                  ),
              ],
            ),
    );
  }
}

/// The player's own tunes and sets.
class _Saved extends StatelessWidget {
  const _Saved({required this.services});
  final Services services;

  @override
  Widget build(BuildContext context) => DefaultTabController(
    length: 2,
    child: SafeArea(
      bottom: false,
      child: Column(
        children: [
          const TabBar(tabs: [Tab(text: 'Tunes'), Tab(text: 'Sets')]),
          Expanded(
            child: TabBarView(
              children: [MyTunesPage(services: services), SetsPage(services: services)],
            ),
          ),
        ],
      ),
    ),
  );
}
