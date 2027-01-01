import json
import traceback

from calibre.gui2.actions import InterfaceAction
from qt.core import QApplication, QLineEdit, QResource, QSize, QTimer, Qt, QToolButton

# Scope button styling to the library window, leaving popup menus untouched.
FLAT = """
QToolButton {
    background-color: transparent;
    border: 1px solid transparent;
    border-radius: 6px;
    padding: 3px 5px;
}
QToolButton:enabled:hover { background-color: rgba(128, 128, 128, 32); }
QToolButton:checked { background-color: rgba(128, 128, 128, 50); }
QToolButton:enabled:pressed, QToolButton:enabled:open {
    background-color: rgba(128, 128, 128, 68);
}
QToolButton:focus { border-color: palette(highlight); }
"""

# A split button paints menu-arrow, an instant popup paints menu-indicator.
# Keep the entire right edge clickable even with a small chevron.
MENU = """
QToolButton { padding-right: 16px; }
QToolButton::menu-button { width: 16px; border: none; }
QToolButton::menu-arrow, QToolButton::menu-indicator {
    subcontrol-origin: padding;
    subcontrol-position: center right;
    width: 9px;
    height: 9px;
    right: 4px;
    CHEVRON
}
"""


def menu_style():
    mode = 'dark' if QApplication.instance().is_dark_theme else 'light'
    icon = f':/icons/calibre-user-any-{mode}/images/mac-chevron.png'
    image = f'image: url({icon});' if QResource(icon).isValid() else ''
    return MENU.replace('CHEVRON', image)


# Keep Calibre's own buttons and actions. Separators mark the boundaries
# of each group, including in custom layouts and on the device toolbar.
TOOLBAR = """
QToolBar { spacing: 0px; padding: 4px 6px; border: none; }
QToolBar::separator { width: 10px; background: transparent; }
QToolButton {
    background-color: rgba(255, 255, 255, OPACITY);
    border-radius: 15px;
    padding: 4px 8px;
}
QToolButton[joinLeft="true"] {
    border-top-left-radius: 0;
    border-bottom-left-radius: 0;
}
QToolButton[joinRight="true"] {
    border-top-right-radius: 0;
    border-bottom-right-radius: 0;
}
"""


def style_toolbar(bar):
    previous = None
    for action in bar.actions():
        button = bar.widgetForAction(action)
        if action.isSeparator() or not isinstance(button, QToolButton):
            previous = None
            continue
        button.setProperty('hasDropdown', action.menu() is not None)
        button.setProperty('joinLeft', previous is not None)
        button.setProperty('joinRight', False)
        if previous is not None:
            previous.setProperty('joinRight', True)
        previous = button
    opacity = '24' if QApplication.instance().is_dark_theme else '160'
    dropdowns = menu_style().replace('QToolButton', 'QToolButton[hasDropdown="true"]')
    return FLAT + TOOLBAR.replace('OPACITY', opacity) + dropdowns


def hide_window_title(widget, hidden):
    # On macOS Qt's winId is an NSView. Hide only the visible NSWindow title,
    # leaving the library name available to the Window menu and accessibility.
    import ctypes as c
    objc = c.CDLL('/usr/lib/libobjc.A.dylib')
    ptr = c.c_void_p
    selector = objc.sel_registerName
    selector.argtypes = [c.c_char_p]
    selector.restype = ptr
    get_window = c.CFUNCTYPE(ptr, ptr, ptr)(('objc_msgSend', objc))
    set_visibility = c.CFUNCTYPE(None, ptr, ptr, c.c_long)(('objc_msgSend', objc))
    window = get_window(int(widget.winId()), selector(b'window'))
    if window:
        set_visibility(window, selector(b'setTitleVisibility:'), int(hidden))


# Calibre calls the Get Books action "Store" internally.
HIDDEN_ACTIONS = {'Donate', 'Fetch News', 'Store'}
HIDDEN_MENUS = {'Add Books', 'Edit Metadata', 'Convert Books', 'Save To Disk'}


def compact_layout(actions):
    result = []
    for name in actions:
        if name in HIDDEN_ACTIONS:
            continue
        if name is None and (not result or result[-1] is None):
            continue
        result.append(name)
    if result and result[-1] is None:
        result.pop()
    return result


class CompactAction(InterfaceAction):
    name = 'Compact Library Controls'
    action_spec = ('Toggle compact library controls', 'layout.png',
                   'Toggle the full menu bar, toolbar, search controls and status bar', 'Ctrl+Alt+Shift+K')
    dont_add_to = frozenset(('toolbar', 'toolbar-device', 'context-menu', 'menubar', 'menubar-device'))

    def genesis(self):
        self.compact = False
        self.native = None
        self.qaction.triggered.connect(self.toggle)

    def initialization_complete(self):
        QTimer.singleShot(0, self.start_compact)

    def start_compact(self):
        g = self.gui
        bar = g.search_bar
        self.edit = g.search.lineEdit()
        self.leading = [a for a in (g.full_text_search_action, g.advanced_search_toggle_action)
                        if a in self.edit.actions()]
        self.placeholder = self.edit.placeholderText()
        self.buttons = [(w, w.toolButtonStyle(), w.autoRaise()) for w in
                        (g.virtual_library, getattr(g, 'sort_button', None)) if w is not None]
        self.controls = [g.status_bar, bar.search_button]
        extra = g.bars_manager.search_tool_bar
        saved = g.iactions.get('Saved searches')
        if saved is not None:
            self.controls.extend(w for w,a in zip(extra.search_tool_bar_widgets, extra.search_tool_bar_actions)
                                 if a is saved.qaction)
        self.controls = [w for w in self.controls if not w.isHidden()]
        sidebar = g.tb_widget
        targets = [w for w, _, _ in self.buttons] + [
            getattr(sidebar, key, None)
            for key in ('alter_tb', 'toggle_search_button', 'search_button')
        ] + [getattr(g, 'group_by_button', None), getattr(g, 'clear_vl', None)]
        self.flat_buttons = [(w, w.styleSheet()) for w in targets if isinstance(w, QToolButton)]
        self.toolbar_sizes = {bar: bar.iconSize() for bar in g.bars_manager.main_bars}
        self.toolbar_styles = {bar: bar.styleSheet() for bar in g.bars_manager.main_bars}
        self.toggle()

    def remove_native_toolbar(self):
        if self.native is not None:
            self.native.detach()
            self.native = None

    def shutting_down(self):
        self.remove_native_toolbar()
        return super().shutting_down()

    def mount_native_toolbar(self):
        manager = self.gui.bars_manager
        resources = self.interface_action_base_plugin.load_resources(['Toolbar.json', 'Toolbar.archive'])
        if 'Toolbar.archive' not in resources:
            return
        layout = json.loads(resources['Toolbar.json'])
        names = layout['actions']
        if names != compact_layout(manager.bar_actions[0]):
            return
        from calibre_plugins.compact_library_controls.native import NativeToolbar
        actions = {name: self.gui.iactions[name].qaction for name in names if name}
        self.native = NativeToolbar(manager.main_bars[0], layout['width'], layout['height'])
        self.native.mount(resources['Toolbar.archive'], layout['controls'], actions)

    def update_toolbars(self):
        # Rebuild only the main toolbars. Hiding shared QActions would also
        # disable entries in other menus and their keyboard shortcuts.
        manager = self.gui.bars_manager
        for bar, actions in zip(manager.main_bars, manager.bar_actions):
            if HIDDEN_ACTIONS.intersection(actions):
                bar.init_bar(compact_layout(actions) if self.compact else actions)
                bar.update_lm_actions()
            bar.setIconSize(QSize(20, 20) if self.compact else self.toolbar_sizes[bar])
            extra = style_toolbar(bar) if self.compact else ''
            bar.setStyleSheet(self.toolbar_styles[bar] + extra)
            bar.preferred_width = bar.sizeHint().width()

    def update_menus(self):
        manager = self.gui.bars_manager
        # The last two layouts drive the native menus with and without a
        # device. Filter only the runtime copies, never the saved preferences.
        if self.compact:
            self.full_layouts = manager.bar_actions
            menus = tuple(tuple(name for name in layout if name not in HIDDEN_MENUS)
                          for layout in self.full_layouts[-2:])
            self.compact_layouts = self.full_layouts[:-2] + menus
            manager.bar_actions = self.compact_layouts
        elif manager.bar_actions is self.compact_layouts:
            # Leave any new layout loaded from Preferences intact.
            manager.bar_actions = self.full_layouts
        manager.update_bars()

    def toggle(self, checked=False):
        if not hasattr(self, 'controls'):
            return
        self.compact = not self.compact
        hide_window_title(self.gui, self.compact)
        self.remove_native_toolbar()
        self.update_toolbars()
        self.update_menus()
        if self.compact:
            try:
                self.mount_native_toolbar()
            except Exception:
                traceback.print_exc()
                self.remove_native_toolbar()
        for action in self.leading:
            if self.compact:
                self.edit.removeAction(action)
            elif action not in self.edit.actions():
                self.edit.addAction(action, QLineEdit.ActionPosition.LeadingPosition)
        self.edit.setPlaceholderText('Search library' if self.compact else self.placeholder)
        for button, style, raised in self.buttons:
            button.setToolButtonStyle(Qt.ToolButtonStyle.ToolButtonIconOnly if self.compact else style)
            button.setAutoRaise(self.compact or raised)
        for w, original in self.flat_buttons:
            extra = menu_style() if w.menu() is not None else ""
            w.setStyleSheet(original + FLAT + extra if self.compact else original)
        for w in self.controls:
            w.setVisible(not self.compact)
