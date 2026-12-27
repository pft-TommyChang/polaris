import 'package:contextual_menu/contextual_menu.dart' as native;

/// One right-click menu entry: an action, a checkable action, or a submenu.
/// `null` in a list draws a separator.
class ContextMenuItem {
  const ContextMenuItem(
    this.label, {
    this.onSelected,
    this.checked,
    this.submenu,
  });

  final String label;
  final void Function()? onSelected;

  /// Non-null makes this a checkable item showing ✓ when true.
  final bool? checked;

  /// Non-null makes this a submenu (›).
  final List<ContextMenuItem?>? submenu;
}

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
  void show(List<ContextMenuItem?> items) =>
      native.popUpContextualMenu(_menu(items));

  static native.Menu _menu(List<ContextMenuItem?> items) => native.Menu(
    items: [
      for (final item in items)
        switch (item) {
          null => native.MenuItem.separator(),
          ContextMenuItem(:final label, :final submenu?) =>
            native.MenuItem.submenu(label: label, submenu: _menu(submenu)),
          ContextMenuItem(:final label, :final checked?) =>
            native.MenuItem.checkbox(
              label: label,
              checked: checked,
              onClick: (_) => item.onSelected?.call(),
            ),
          ContextMenuItem(:final label) => native.MenuItem(
            label: label,
            onClick: (_) => item.onSelected?.call(),
          ),
        },
    ],
  );
}
