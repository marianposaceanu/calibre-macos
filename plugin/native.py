"""Mount the Swift-built AppKit toolbar on Calibre's main thread."""
import ctypes as c
from functools import lru_cache

from PyQt6 import sip
from qt.core import QEvent, Qt, QTimer, QToolButton, QWidget

Ptr = c.c_void_p
Int = c.c_long
objc = c.CDLL('/usr/lib/libobjc.A.dylib')


def function(name, result, *args):
    return c.CFUNCTYPE(result, *args)((name, objc))


selector = function('sel_registerName', Ptr, c.c_char_p)
get_class = function('objc_getClass', Ptr, c.c_char_p)


@lru_cache(None)
def message(result, types):
    return function('objc_msgSend', result, Ptr, Ptr, *types)


def send(obj, name, *args, result=Ptr, types=None):
    if types is None:
        types = (Ptr,) * len(args)
    return message(result, types)(obj, selector(name.encode()), *args)


def string(text):
    return send(get_class(b'NSString'), 'stringWithUTF8String:', text.encode(), types=(c.c_char_p,))


def decode(data):
    # Only ever decode the view archive from our own executable plugin ZIP.
    blob = send(get_class(b'NSData'), 'dataWithBytes:length:', data, len(data),
                types=(c.c_char_p, Int))
    reader = send(send(get_class(b'NSKeyedUnarchiver'), 'alloc'),
                  'initForReadingFromData:error:', blob, None)
    if not reader:
        raise ValueError('Cannot read toolbar archive')
    try:
        send(reader, 'setRequiresSecureCoding:', False, types=(c.c_bool,), result=None)
        root = send(reader, 'decodeObjectForKey:', string('root'))
        send(reader, 'finishDecoding', result=None)
        if not root or send(reader, 'error'):
            raise ValueError('Cannot decode toolbar views')
        return send(root, 'retain')
    finally:
        send(reader, 'release', result=None)


def children(view):
    views = send(view, 'subviews')
    return [send(views, 'objectAtIndex:', i, types=(Int,))
            for i in range(send(views, 'count', result=Int))]


@c.CFUNCTYPE(None, Ptr, Ptr, Ptr)
def clicked(target, action, sender):
    callback = callbacks.get(sender)
    if callback:
        QTimer.singleShot(0, callback)


callbacks = {}
action_selector = selector(b'calibreCompactClick:')


@lru_cache(None)
def button_target():
    allocate = function('objc_allocateClassPair', Ptr, Ptr, c.c_char_p, Int)
    add = function('class_addMethod', c.c_bool, Ptr, Ptr, Ptr, c.c_char_p)
    register = function('objc_registerClassPair', None, Ptr)
    cls = allocate(get_class(b'NSObject'), b'CalibreCompactToolbarTarget', 0)
    if not cls or not add(cls, action_selector, clicked, b'v@:@'):
        raise RuntimeError('Cannot register AppKit toolbar actions')
    register(cls)
    return send(cls, 'new')


def bind(button, title, callback):
    callbacks[button] = callback
    label = string(title)
    send(button, 'setToolTip:', label, result=None)
    send(button, 'setAccessibilityLabel:', label, result=None)
    send(button, 'setTarget:', button_target(), result=None)
    send(button, 'setAction:', action_selector, result=None)


def prepare(root):
    buttons = []
    interactive = selector(b'setEffectIsInteractive:')
    for glass in children(root):
        send(glass, 'setCornerRadius:', 17.0, types=(c.c_double,), result=None)
        if send(glass, 'respondsToSelector:', interactive, result=c.c_bool):
            send(glass, 'setEffectIsInteractive:', True, types=(c.c_bool,), result=None)
        buttons.extend(children(send(glass, 'contentView')))
    return buttons


class NativeToolbar(QWidget):
    """Reuse the live Qt buttons for command state, menus and keyboard shortcuts."""

    def __init__(self, bar, width, height):
        super().__init__(bar)
        self.setAttribute(Qt.WidgetAttribute.WA_DontCreateNativeAncestors)
        self.bar = bar
        self.required_width = width + 14
        self.setFixedHeight(height)
        self.setAutoFillBackground(True)
        self.links = []
        self.native_buttons = []

    def mount(self, data, controls, actions):
        root = decode(data)
        try:
            self.native_buttons = prepare(root)
            by_tag = {send(b, 'tag', result=Int): b for b in self.native_buttons}
            if set(by_tag) != set(range(1, len(controls) + 1)):
                raise ValueError('Toolbar controls do not match the layout')
            for tag, control in enumerate(controls, 1):
                action = actions[control['action']]
                button = self.bar.widgetForAction(action)
                if not isinstance(button, QToolButton):
                    raise ValueError('Toolbar layout changed')
                instant = button.popupMode() == QToolButton.ToolButtonPopupMode.InstantPopup
                menu = control['menu'] or instant
                if menu and not action.menu():
                    raise ValueError('Missing menu for ' + control['action'])
                native = by_tag[tag]
                title = action.iconText().replace('&', '') or control['action']
                bind(native, title + (' ▾' if menu else ''), button.showMenu if menu else action.trigger)
                self.links.append((native, action))
                if not control['menu']:
                    action.changed.connect(self.sync)
            self.reposition()
            send(int(self.winId()), 'addSubview:', root, result=None)
            self.bar.installEventFilter(self)
            self.sync()
            QTimer.singleShot(0, self.order_front)
        finally:
            send(root, 'release', result=None)

    def sync(self):
        for native, action in self.links:
            send(native, 'setEnabled:', action.isEnabled(), types=(c.c_bool,), result=None)
        self.reposition()

    def reposition(self):
        if not self.links:
            return
        self.setGeometry(6, (self.bar.height() - self.height()) // 2,
                         max(0, self.bar.width() - 6), self.height())
        self.setVisible(self.bar.width() >= max(self.required_width, self.bar.sizeHint().width())
                        and all(action.isVisible() for _, action in self.links))

    def order_front(self):
        # Qt can create native siblings after winId() during initial layout.
        # Force AppKit to order the host above them even when Qt thinks it is first.
        self.lower()
        self.raise_()

    def eventFilter(self, obj, event):
        if event.type() in (QEvent.Type.Resize, QEvent.Type.Show):
            self.reposition()
        elif event.type() in (QEvent.Type.ActionRemoved, QEvent.Type.ActionAdded):
            # Preferences rebuilt the toolbar. Leave the new Qt layout intact.
            self.hide()
            self.bar.removeEventFilter(self)
            self.unbind()
        return False

    def unbind(self):
        for button in self.native_buttons:
            callbacks.pop(button, None)
        for action in {action for _, action in self.links}:
            if not sip.isdeleted(action):
                action.changed.disconnect(self.sync)
        self.links.clear()
        self.native_buttons.clear()

    def detach(self):
        self.bar.removeEventFilter(self)
        self.hide()
        self.unbind()
        self.deleteLater()
