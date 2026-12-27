import 'package:contextual_menu/contextual_menu.dart' as native;

/// One right-click menu entry; `null` in a list draws a separator.
typedef ContextMenuItem = ({String label, void Function() onSelected});

/// Shows right-click menus. The app uses [NativeContextMenu]; tests pass a
/// fake, since the native menu can't open inside widget tests.
abstract interface class ContextMenu {
  void show(List<ContextMenuItem?> items);
}

/// The macOS system menu at the pointer, like Sirius' card menu
/// (contextual_menu package).
class NativeContextMenu implements ContextMenu {
  const NativeContextMenu();

  @override
  void show(List<ContextMenuItem?> items) => native.popUpContextualMenu(
    native.Menu(
      items: [
        for (final item in items)
          if (item == null)
            native.MenuItem.separator()
          else
            native.MenuItem(
              label: item.label,
              onClick: (_) => item.onSelected(),
            ),
      ],
    ),
  );
}
