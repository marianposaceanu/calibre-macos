import AppKit
import Foundation

// Build the interface on the Mac that will use it. Calibre loads the resulting
// AppKit views as a resource, so no third-party library runs inside the app.
let groups = [
    [("Add Books", "plus"), ("Edit Metadata", "tag")],
    [("Convert Books", "arrow.triangle.2.circlepath"), ("View", "book")],
    [("Choose Library", "books.vertical")],
    [("Save To Disk", "tray.and.arrow.down"), ("Connect Share", "square.and.arrow.up")],
    [("Remove Books", "trash"), ("Tweak ePub", "square.and.pencil")]
]

@available(macOS 26, *)
func buildToolbar(at directory: URL) throws {
    _ = NSApplication.shared
    let height: CGFloat = 34
    let root = NSView(frame: .zero)
    struct Control: Encodable {
        let action: String
        let menu: Bool
    }
    struct Layout: Encodable {
        let width, height: CGFloat
        let actions: [String?]
        let controls: [Control]
    }
    var actions = [String?]()
    var controls = [Control]()
    var x: CGFloat = 0

    for group in groups {
        if !actions.isEmpty { actions.append(nil) }
        let surface = NSGlassEffectView(frame: .zero)
        let content = NSView(frame: .zero)
        var offset: CGFloat = 4
        for (name, symbol) in group {
            actions.append(name)
            let hasMenu = name != "Tweak ePub"
            for arrow in hasMenu ? [false, true] : [false] {
                let icon = arrow ? "chevron.down" : symbol
                let config = NSImage.SymbolConfiguration(
                    pointSize: arrow ? 9 : 16, weight: arrow ? .semibold : .regular)
                guard let image = NSImage(systemSymbolName: icon, accessibilityDescription: nil)?
                    .withSymbolConfiguration(config) else { throw CocoaError(.fileReadUnknown) }
                let button = NSButton(image: image, target: nil, action: nil)
                controls.append(Control(action: name, menu: arrow))
                button.tag = controls.count
                button.isBordered = false
                button.bezelStyle = .toolbar
                button.imagePosition = .imageOnly
                button.contentTintColor = arrow ? .secondaryLabelColor : .labelColor
                let width: CGFloat = arrow ? 18 : (hasMenu ? 30 : 34)
                button.frame = NSRect(x: offset, y: 0, width: width, height: height)
                content.addSubview(button)
                offset += width
            }
        }
        surface.frame = NSRect(x: x, y: 0, width: offset + 4, height: height)
        content.frame = surface.bounds
        surface.contentView = content
        root.addSubview(surface)
        x = surface.frame.maxX + 10
    }
    root.setFrameSize(NSSize(width: x - 10, height: height))
    // AppKit controls use NSCoding. Package this private archive with the plugin.
    let data = try NSKeyedArchiver.archivedData(withRootObject: root, requiringSecureCoding: false)
    try data.write(to: directory.appendingPathComponent("Toolbar.archive"))
    let layout = Layout(width: root.frame.width, height: height, actions: actions, controls: controls)
    try JSONEncoder().encode(layout).write(to: directory.appendingPathComponent("Toolbar.json"))
}

if #available(macOS 26, *) {
    try buildToolbar(at: URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true))
}
