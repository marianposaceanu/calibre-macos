"""Use the installed plugin and synthetic actions in the disposable profile."""
import json
from zipfile import ZipFile

from calibre.customize.ui import config
from calibre.gui2 import Application, gprefs
from qt.core import QAction, QMenu, QTimer, QToolBar, QToolButton


def check_native_toolbar():
    with ZipFile(config["plugins"]["Compact Library Controls"]) as package:
        if "Toolbar.archive" not in package.namelist():
            print("Qt fallback installed, skipping native UI checks.")
            return
        data = package.read("Toolbar.archive")
        layout = json.loads(package.read("Toolbar.json"))

    from calibre_plugins.compact_library_controls import native
    from calibre_plugins.compact_library_controls.action import compact_layout

    assert layout["actions"] == compact_layout(gprefs["action-layout-toolbar"])
    app = Application([])
    bar = QToolBar()
    events = []
    actions = {}
    for name in layout["actions"]:
        if name is None:
            bar.addSeparator()
            continue
        action = actions[name] = QAction(name, bar)
        action.triggered.connect(lambda checked, key=name: events.append((key, False)))
        if name != "Tweak ePub":
            menu = QMenu(bar)
            menu.addAction("Sample command")
            menu.aboutToShow.connect(lambda key=name: events.append((key, True)))
            menu.aboutToShow.connect(lambda m=menu: QTimer.singleShot(0, m.close))
            action.setMenu(menu)
        bar.addAction(action)
        button = bar.widgetForAction(action)
        mode = QToolButton.ToolButtonPopupMode
        button.setPopupMode(mode.InstantPopup if name == "Connect Share" else mode.MenuButtonPopup)

    bar.resize(1400, 48)
    bar.show()
    app.processEvents()
    host = native.NativeToolbar(bar, layout["width"], layout["height"])
    host.mount(data, layout["controls"], actions)
    app.processEvents()
    assert host.isVisible()
    assert len(host.native_buttons) == 17
    for button in host.native_buttons:
        tag = native.send(button, "tag", result=native.Int)
        entry = layout["controls"][tag - 1]
        name = entry["action"]
        native.send(button, "performClick:", None, result=None)
        app.processEvents()
        assert events == [(name, entry["menu"] or name == "Connect Share")], events
        events.clear()

    actions["Add Books"].setEnabled(False)
    assert not native.send(host.native_buttons[0], "isEnabled", result=native.c.c_bool)
    bar.resize(320, 48)
    app.processEvents()
    assert host.isHidden()
    bar.resize(1400, 48)
    app.processEvents()
    assert host.isVisible()
    host.detach()
    assert not native.callbacks
    bar.close()
    print("Native toolbar actions, dropdowns, resizing and cleanup passed.")


check_native_toolbar()
