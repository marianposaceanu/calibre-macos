# Calibre for macOS · appearance preset

Give Calibre a compact Mac toolbar, a quieter cover grid and a sidebar with distinct category symbols. The installer builds **182 light and dark icon pairs** on your Mac, applies a small set of preferences, and installs the included **Compact Library Controls** plugin.

## Install

Tested with Calibre 9.21.0 on macOS 27.3.1. You need Calibre 9.21 or later and Xcode or the Command Line Tools with Swift and AppKit. Run `xcode-select --install` if needed. The installer uses Calibre’s bundled Python.

1. Open Calibre once to finish setup. If you want the tag groups, select the library to customize.
2. Quit Calibre and stop any standalone Calibre content server.
3. Run these commands in Terminal.

```bash
gh repo clone marianposaceanu/calibre-macos
cd calibre-macos
./install.sh --with-groups
open -a calibre
```

You can also download the repository ZIP from GitHub and run the script from the extracted folder. Review the [installer](setup_theme.py) and [plugin](plugin/action.py) before running them. The plugin runs inside Calibre.

| Command | Effect |
| --- | --- |
| `./install.sh` | Apply the appearance and compact controls only. |
| `./install.sh --with-groups` | Also set up the sidebar in the last active library. |
| `./install.sh --library "$HOME/Calibre Library"` | Apply the appearance and set up groups in the specified library folder containing `metadata.db`. |
| `./install.sh --restore "/path/to/backup"` | Restore the previous appearance and any library preferences saved in that backup. |

For a nonstandard app location, set `CALIBRE_APP` to the full path of `calibre.app`. Calibre’s `CALIBRE_CONFIG_DIRECTORY` is honored. Run as your normal user.

## What changes

- **Toolbar and search** — Small icon-only controls, flat buttons, and a single search field. Press Return to search. Compact mode hides the entire status bar. Press **⌘⌥⇧K** to bring back Layout, Jobs, status messages and the full search controls. Press it again to return to compact mode.
- **Library** — System font and colors, light and dark grid backgrounds, subtle cover shadows and a wide layout with the sidebar on the left. The column count adjusts with window size. Toolbar action order stays intact.
- **Sidebar** — Eleven accent-colored symbols for Tags and the ten optional categories. The installer renders these using the current Mac accent color. Rerun it to refresh the accent.
- **Optional groups** — Matching existing tags appear in expandable User Categories. The flat Tags list remains visible without alphabetical buckets. The preset hides the other built-in sidebar categories, including Authors and Formats. You can show them again from the Tag Browser.

The appearance applies across the Calibre profile. The grouping options affect one library at a time. They merge existing category entries, skip absent tags and preserve book-tag assignments. Rerun with groups after adding new matching tags. These are static Calibre User Categories.

## Customize

- [settings.json](settings.json) controls the layout and appearance.
- [categories.json](categories.json) maps 100 distinct tags to ten groups. The lists use space-separated tag names and match without regard to case. A tag can appear in several groups.
- [theme/symbols.txt](theme/symbols.txt) and [theme/sidebar.txt](theme/sidebar.txt) map Calibre icon names to system symbols. The renderer tries symbol names from left to right. An optional final color token sets the tint. A missing symbol stops the build before installation.

The repository contains source code and mappings. No personal Calibre database, books, covers, search history, generated symbol artwork or compiled plugin is included.

## Restore

Each install prints a private backup path under `macos-appearance-backups` in the active Calibre configuration directory. Keep that folder local. It can contain your category names, library path, previous icons and a previous copy of the plugin.

Quit Calibre and the content server. Replace the example path with the folder printed during installation.

```bash
./install.sh --restore "$HOME/Library/Preferences/calibre/macos-appearance-backups/before-EXAMPLE"
open -a calibre
```

Restore from the same profile with the original library still in place. Restoring resets the affected preferences, including subsequent edits to those category lists. For several installs, restore the backups in reverse order. The backups cover the affected settings and assets only. Keep a separate backup of your books.

To disable only the compact controls, search for **Compact Library Controls** in Calibre’s plugin preferences. The plugin uses Calibre UI internals that may change in a future release.

## Test

With Calibre closed, run `./tests/smoke.sh`. It creates a temporary profile and sample library, checks the light and dark icon resources, tests repeated installs and verifies restoration. The test removes its temporary files on exit.
