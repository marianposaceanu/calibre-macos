# Calibre for macOS

Two ways to work with your existing Calibre library. Choose the [plugin](PLUGIN.md) to simplify Calibre’s own window or [Folio](folio/README.md) to browse and manage books in a native SwiftUI app.

```text
                Your Calibre library
                         |
             +-----------+-----------+
             |                       |
     Calibre + plugin              Folio
     Compact controls         Native macOS app
             |                       |
   ./install.sh --plugin     ./install.sh --folio
```

## Get started

Both options use **Calibre 9.21 or later** and **Swift**. Install [Calibre](https://calibre-ebook.com/download_osx) in Applications and open your library once. Install Xcode or run `xcode-select --install` for the Command Line Tools.

[Download the ZIP](https://github.com/marianposaceanu/calibre-macos/archive/refs/heads/main.zip) and open the extracted folder in Terminal, or clone with GitHub CLI.

```bash
gh repo clone marianposaceanu/calibre-macos
cd calibre-macos
```

## 1. Calibre plugin

**Compact Library Controls** simplifies the menus and toolbar, widens the cover grid and keeps Calibre’s device sync and other plugins available. The installer renders icons on your Mac and adds native AppKit toolbar controls on supported systems.

Quit Calibre and its standalone content server before installing. Keep the backup path printed by the installer.

```bash
./install.sh --plugin
open -a calibre
```

Press **⌘⌥⇧K** to switch between compact and full controls. Running `./install.sh` without arguments still installs the plugin. Use `./install.sh --plugin --with-groups` to group existing tags in the last opened library.

[Plugin guide · Toolbar, tag groups, customization and restore](PLUGIN.md)

## 2. Folio native app

**Folio** runs in its own window on **macOS 27 or later** and requires the macOS 27 SDK to build. It uses Calibre’s local tools for library operations. You can install it independently of the plugin.

```bash
./install.sh --folio
open "$HOME/Applications/Folio.app"
```

Browse covers, search, import books, edit metadata and convert formats. Double-click a book to open it in the default Mac viewer, preferring PDF, then EPUB, then other formats.

Quit Calibre and its standalone content server before changing the library in Folio. Use Calibre for device sync and GUI plugins.

[Folio guide · Shortcuts, library operations, updates and removal](folio/README.md)
