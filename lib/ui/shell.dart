import 'package:material_ui/material_ui.dart';

import '../core/sharing.dart';
import '../core/tune.dart';
import '../main.dart';
import 'home_page.dart';
import 'import_page.dart';
import 'my_tunes_page.dart';

/// The two tabs, along the bottom on phones and down the side on wide screens.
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
    (label: 'My Tunes', icon: Icons.bookmarks_outlined, selected: Icons.bookmarks),
  ];

  @override
  void initState() {
    super.initState();
    AbcInbox.listen(_opened);
  }

  void _opened(List<Tune> tunes) {
    if (mounted) openTunes(context, widget.services, tunes);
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
        MyTunesPage(services: widget.services),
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
