"""Run with Calibre's embedded Python via install.sh."""
import io
import json
import os
from pathlib import Path
import shutil
import sys
import tempfile
from zipfile import ZipFile

from calibre.constants import config_dir, numeric_version
from calibre.customize.ui import add_plugin, config, remove_plugin
from calibre.db.legacy import LibraryDatabase
from calibre.gui2 import gprefs
from calibre.gui2.icon_theme import install_icon_theme
from calibre.utils.config import prefs

PROFILE = Path(config_dir).resolve()
WORK = Path(os.environ["BUILD_DIR"])
PLUGIN = "Compact Library Controls"
GROUPS = json.loads(Path("categories.json").read_text())
LIB_KEYS = ("user_categories", "tag_browser_category_order",
            "tag_browser_hidden_categories", "tag_browser_dont_collapse")
BUILTINS = ["authors", "languages", "series", "formats", "publisher",
            "rating", "news", "tags", "identifiers"]


def build():
    """Package everything before changing the profile."""
    with ZipFile(WORK / "controls.zip", "w") as archive:
        for name in ("action.py", "native.py", "__init__.py", "plugin-import-name-compact_library_controls.txt"):
            archive.write(Path("plugin") / name, name)
        if all((WORK / name).is_file() for name in ("Toolbar.archive", "Toolbar.json")):
            for name in ("Toolbar.archive", "Toolbar.json"):
                archive.write(WORK / name, name)
    images = io.BytesIO()
    with ZipFile(images, "w") as archive:
        for image in sorted((WORK / "icons").rglob("*.png")):
            archive.write(image, image.relative_to(WORK / "icons"))
        count = len(archive.namelist()) // 2
    metadata = dict(name="local-mac-symbols", title="Mac Symbols", author="Local",
                    color_palette="any", number=count,
                    user_msg="System symbols for light and dark appearances")
    install_icon_theme(metadata, images, str(WORK / "icons-any.rcc"), "any")
    print(f"Built {count} light/dark icon pairs.")


def appearance():
    settings = json.loads(Path("settings.json").read_text())
    layout = "main_window_central_widget_state"
    settings[layout] = {**(gprefs.get(layout) or {}), **settings[layout]}
    icons = dict(gprefs["tags_browser_category_icons"])
    icons["tags"] = "mac-symbols-tags.png"
    for name, group in GROUPS.items():
        icons["@" + name] = "mac-symbols-" + group["icon"] + ".png"
    settings["tags_browser_category_icons"] = icons
    return settings


def library_settings(db):
    current = db.prefs
    tags = {t.casefold(): t for t in db.new_api.all_field_names("tags")}
    categories = dict(current.get("user_categories", {}))
    order = list(current.get("tag_browser_category_order") or BUILTINS)
    hidden = set(current.get("tag_browser_hidden_categories", []))
    flat = set(current.get("tag_browser_dont_collapse", []))
    hidden.update(set(BUILTINS) - {"tags"})
    hidden.discard("tags")
    for name, group in GROUPS.items():
        matches = [tags[t.casefold()] for t in group["tags"].split() if t.casefold() in tags]
        if not matches:
            continue
        key = next((k for k in categories if k.casefold() == name.casefold()), name)
        entries = list(categories.get(key, []))
        existing = {(item[0].casefold(), item[1]) for item in entries}
        entries.extend([t, "tags", 0] for t in matches if (t.casefold(), "tags") not in existing)
        categories[key] = entries
        hidden.discard("@" + key)
        if "@" + key not in order:
            order.append("@" + key)
    return dict(user_categories=categories, tag_browser_category_order=order,
                tag_browser_hidden_categories=sorted(hidden),
                tag_browser_dont_collapse=sorted(flat | {"tags"}))


def snapshot(mapping, keys):
    # Distinguish an explicit setting from a default supplied by Calibre.
    return {key: mapping[key] for key in keys if key in mapping}


def update(mapping, keys, values):
    for key in keys:
        if key in values:
            mapping[key] = values[key]
        elif key in mapping:
            del mapping[key]


def backup(db, library, settings, files):
    root = PROFILE / "macos-appearance-backups"
    root.mkdir(exist_ok=True)
    folder = Path(tempfile.mkdtemp(prefix="before-", dir=root))
    state = dict(profile=str(PROFILE), library=str(library) if library else None,
                 keys=list(settings), ui=snapshot(gprefs, settings),
                 library_settings=snapshot(db.prefs, LIB_KEYS) if db else {},
                 files=list(files))
    for relative in files:
        src = PROFILE / relative
        if src.is_symlink() or src.parent.is_symlink():
            raise SystemExit(f"Refusing to overwrite a symlink at {src}")
        if src.exists():
            dest = folder / relative
            dest.parent.mkdir(exist_ok=True)
            shutil.copy2(src, dest)
    old_plugin = config["plugins"].get(PLUGIN)
    if old_plugin:
        shutil.copy2(old_plugin, folder / "controls.zip")
    (folder / "state.json").write_text(json.dumps(state, indent=2))
    print(f"Backup saved to {folder}", flush=True)
    return folder, state


def replace_file(src, dest):
    if src.is_file():
        dest.parent.mkdir(exist_ok=True)
        shutil.copyfile(src, dest)
    else:
        dest.unlink(missing_ok=True)


def restore(folder, state, db):
    for relative in state["files"]:
        replace_file(folder / relative, PROFILE / relative)
    if (folder / "controls.zip").exists():
        add_plugin(str(folder / "controls.zip"))
    elif PLUGIN in config["plugins"]:
        remove_plugin(PLUGIN)
    with gprefs:
        update(gprefs, state["keys"], state["ui"])
    if db:
        update(db.prefs, LIB_KEYS, state["library_settings"])


def install(db, library):
    build()
    settings = appearance()
    lib = library_settings(db) if db else None
    files = {"icons-any.rcc": WORK / "icons-any.rcc",
             "icons-light.rcc": None, "icons-dark.rcc": None}
    for path in (WORK / "sidebar").glob("*.png"):
        files["tb_icons/" + path.name] = path
    folder, state = backup(db, library, settings, files)
    try:
        for relative, src in files.items():
            dest = PROFILE / relative
            if src is None:
                dest.unlink(missing_ok=True)
            else:
                replace_file(src, dest)
        add_plugin(str(WORK / "controls.zip"))
        with gprefs:
            gprefs.update(settings)
        if db:
            update(db.prefs, LIB_KEYS, lib)
    except BaseException:
        print("Installation failed. Restoring the previous settings.", file=sys.stderr)
        restore(folder, state, db)
        raise


def main():
    if numeric_version < (9, 21, 0):
        raise SystemExit("Calibre 9.21 or later is required.")
    args = sys.argv[1:]
    caller = Path(os.environ["CALLER_DIR"])
    mode = args[0] if args else ""
    library = None
    if mode == "--restore":
        folder = (caller / args[1]).resolve()
        if folder.parent != PROFILE / "macos-appearance-backups":
            raise SystemExit("Use a backup from this Calibre profile.")
        state = json.loads((folder / "state.json").read_text())
        if state["profile"] != str(PROFILE):
            raise SystemExit("This backup belongs to a different profile.")
        library = state["library"]
    elif mode == "--library":
        library = caller / args[1]
    elif mode == "--with-groups":
        library = prefs["library_path"]
        if not library:
            raise SystemExit("Open a library in Calibre first, or use --library PATH.")
    db = None
    if library:
        library = Path(library).expanduser().resolve()
        if not (library / "metadata.db").is_file():
            raise SystemExit(f"No Calibre library at {library}")
        db = LibraryDatabase(str(library))
    try:
        if mode == "--restore":
            restore(folder, state, db)
        else:
            install(db, library)
    finally:
        if db is not None:
            db.close()
    print("Done. Open Calibre to see the changes.")


if __name__ == "__main__":
    main()
