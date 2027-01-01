from calibre.gui2.actions import InterfaceAction
from qt.core import QLineEdit, QTimer, Qt, QToolButton

# Keep the system palette and the normal Qt menu indicators. Scope these
# rules to the main window buttons, leaving their popup menus untouched.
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

MENU = """
QToolButton { padding-right: 10px; }
QToolButton::menu-indicator {
    subcontrol-origin: padding;
    subcontrol-position: center right;
    width: 8px;
    height: 8px;
    right: 2px;
}
"""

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
                   'Show or hide extra search controls and the status bar', 'Ctrl+Alt+Shift+K')
    dont_add_to = frozenset(('toolbar', 'toolbar-device', 'context-menu', 'menubar', 'menubar-device'))

    def genesis(self):
        self.compact = False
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
        self.toggle()

    def update_toolbars(self):
        # Rebuild only the main toolbars. Hiding shared QActions would also
        # disable entries in other menus and their keyboard shortcuts.
        manager = self.gui.bars_manager
        for bar, actions in zip(manager.main_bars, manager.bar_actions):
            if HIDDEN_ACTIONS.intersection(actions):
                bar.init_bar(compact_layout(actions) if self.compact else actions)
                bar.update_lm_actions()

    def toggle(self, checked=False):
        if not hasattr(self, 'controls'):
            return
        self.compact = not self.compact
        hide_window_title(self.gui, self.compact)
        self.update_toolbars()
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
            extra = MENU if w.menu() is not None else ""
            w.setStyleSheet(original + FLAT + extra if self.compact else original)
        for w in self.controls:
            w.setVisible(not self.compact)
