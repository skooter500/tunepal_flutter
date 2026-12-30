import 'package:material_ui/material_ui.dart';

/// A button showing one of several options, with a menu to change it.
class Choice<T> extends StatelessWidget {
  const Choice({
    super.key,
    required this.label,
    required this.tooltip,
    required this.value,
    required this.options,
    required this.onSelected,
  });
  final String label;
  final String tooltip;
  final T value;
  final Map<T, String> options;
  final ValueChanged<T> onSelected;

  @override
  Widget build(BuildContext context) => MenuAnchor(
    menuChildren: [
      for (final MapEntry(:key, :value) in options.entries)
        MenuItemButton(
          leadingIcon: Icon(Icons.check, color: key == this.value ? null : Colors.transparent),
          onPressed: () => onSelected(key),
          child: Text(value),
        ),
    ],
    builder: (context, menu, _) => ActionChip(
      tooltip: tooltip,
      label: Row(
        mainAxisSize: MainAxisSize.min,
        children: [Text(label), const Icon(Icons.arrow_drop_down, size: 18)],
      ),
      onPressed: () => menu.isOpen ? menu.close() : menu.open(),
    ),
  );
}
