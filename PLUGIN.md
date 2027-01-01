# Calibre plugin for macOS

[Compare the plugin and Folio](README.md)

*A compact toolbar, a wider cover grid and optional tag groups for your library.*

The preset uses your Mac’s system font, colors and accent. It builds **183 light and dark icon pairs** locally and keeps your toolbar actions in their existing order.

> **Press ⌘⌥⇧K** to restore the full menus, toolbar, window title, status bar, **Layout**, **Jobs** and the full search controls. Press it again to hide them. Calibre starts in compact mode each time you open it.

## Install

You’ll need **Calibre 9.21 or later** and **Xcode or the Command Line Tools** with Swift and AppKit. Run `xcode-select --install` if needed. The installer uses Calibre’s bundled Python.

*Tested with Calibre 9.21.0 on macOS 27.3.1.*

1. Open Calibre once to finish setup. If you want groups, select the library you want to customize.
2. Quit Calibre and stop any standalone Calibre content server.
3. Clone the repository with GitHub CLI or [download the ZIP](https://github.com/marianposaceanu/calibre-macos/archive/refs/heads/main.zip) and open the extracted folder in Terminal.

```bash
gh repo clone marianposaceanu/calibre-macos
cd calibre-macos
```

### Choose one install command

```text
Add tag groups?
|
+-- No  --> ./install.sh --plugin
|
+-- Yes --> Which library?
            |
            +-- Last opened --> ./install.sh --plugin --with-groups
            |
            +-- Specific    --> ./install.sh --plugin --library "$HOME/Calibre Library"
```

For a specific library, use the folder containing `metadata.db`. Every option applies the appearance across your Calibre profile. Tag groups affect only the selected library.

Run the command as your normal user. Save the backup path the installer prints, then reopen Calibre with `open -a calibre`.

**Custom paths** · If Calibre is outside `/Applications`, set `CALIBRE_APP` to the full path of `calibre.app`. The installer respects `CALIBRE_CONFIG_DIRECTORY`.

## Browse your library

### Compact controls

The [Compact Library Controls plugin](plugin/action.py) hides the entire status bar and leaves one search field. Type a query and press **Return**. For advanced search, press **⌘⌥⇧K** or choose **Toggle compact library controls** from **All actions**.

The default **macOS menu bar** keeps the Calibre app menu, the library switcher, **Preferences** and **Help**. You can still use **Add books**, **Edit metadata**, **Convert books** and **Save to disk** from the toolbar.

The **toolbar** hides **Donate**, **Fetch News** and **Get Books**. Press **⌘⌥⇧K** to restore your original menus and toolbar. Your saved layouts stay intact.

The **plus** adds books, the **tag** edits metadata and the **tray** saves books to disk. On split buttons, click the icon for the default action or the chevron for more options.

The sidebar stays on the left. The grid adjusts the number of columns to the window width and uses subtle cover shadows on light and dark backgrounds.

### Native Liquid Glass toolbar

On macOS 26 or later with a matching SDK, the default library toolbar uses five groups of AppKit buttons with SF Symbols. On macOS 27 the glass also responds to interaction. The search field, menus and library grid still use Calibre’s Qt controls.

```text
Install   Swift + AppKit  -->  view archive  -->  local plugin ZIP
Launch    Python plugin   -->  AppKit views inside the Qt window
Click     Native button   -->  Calibre action or dropdown
```

[Swift](native/Toolbar.swift) builds the interface during installation. The [Python bridge](plugin/native.py) loads the bundled views and connects them to Calibre. This keeps the signed app intact. Rerun the installer on each Mac to build the controls locally.

Calibre uses the compact Qt toolbar for custom layouts that differ from the preset, connected devices, narrow windows and systems where the native controls are unavailable. Press **⌘⌥⇧K** for the full Qt toolbar.

### Optional tag groups

The [installer](setup_theme.py) matches existing tags to **10 expandable User Categories**. For example, a book tagged `linux` appears under both **Computer Systems** and **Infrastructure**. Its tags stay the same.

**Tags per group** · The preset maps 100 distinct tags. Some belong to multiple groups. Each `#` represents one tag in [categories.json](categories.json).

```text
Programming               ########################## 26
Software Engineering      #################### 20
Data & AI                 ########## 10
Humanities                ########## 10
Computer Systems          ########## 10
Infrastructure            ######### 9
Design                    ###### 6
Professional Development  ###### 6
Publication Type          ###### 6
Personal Interests        #### 4
```

- **Tags** stays visible as one list without letter headings. You can show hidden categories such as **Authors** and **Formats** again in the Tag Browser.
- **Existing groups** keep their entries. The installer skips missing tags and creates a group only when it finds a match.
- **New tags** need a refresh. Rerun the same grouping command to add them to the static User Categories.

## Customize

- [**Layout and appearance**](settings.json) · Adjust grid spacing, backgrounds, panel visibility and toolbar size.
- [**Tag groups**](categories.json) · Edit the space-separated tag names in each group. Matching ignores case.
- [**Toolbar icons**](theme/symbols.txt) and [**sidebar icons**](theme/sidebar.txt) · List system symbols in order of preference. An optional final color sets the tint. If no symbol matches, the build stops before installation.

Rerun the installer after editing the files or changing your Mac’s accent color. It renders 11 sidebar icons for **Tags** and the ten optional groups.

The repository contains source code and mappings. Your books, covers, database, search history, generated icons and compiled plugin stay on your Mac.

## Restore

**To disable compact mode on startup**, open Calibre’s plugin preferences and disable **Compact Library Controls**. The plugin runs inside Calibre and uses interface details that may change in future releases.

**To undo an installation**, quit Calibre and stop its standalone server. Run the following commands from the repository folder, replacing the example path with the backup path printed during installation.

```bash
./install.sh --plugin --restore "$HOME/Library/Preferences/calibre/macos-appearance-backups/before-EXAMPLE"
open -a calibre
```

Use the same profile and keep the original library in place. If you made several installs, restore the newest backup first and work backward. Restoring replaces the affected settings, including later edits to the saved category lists.

> **Keep backups private.** The `macos-appearance-backups` folder in your Calibre configuration directory can contain library paths, category names, previous icons and a copy of the previous plugin. Back up your books separately.

## Test

With Calibre closed, run `./tests/smoke.sh`. It creates a temporary profile and sample library, checks the light and dark icons, tests repeated installs and verifies restoration. When the native toolbar is available, the test also checks all 17 buttons, including chevrons, against sample actions and verifies the narrow-window fallback. It removes its temporary files on exit.
