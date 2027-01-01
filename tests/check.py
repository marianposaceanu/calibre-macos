import os
from pathlib import Path
import sys
from calibre.constants import config_dir
from calibre.customize.ui import config
from calibre.db.legacy import LibraryDatabase
from calibre.gui2 import gprefs
from calibre.utils.config import prefs

profile = Path(config_dir)
assert profile.resolve() == Path(os.environ["CALIBRE_CONFIG_DIRECTORY"]).resolve()
library = os.environ["DEMO_LIB"]
mode = sys.argv[1]
db = LibraryDatabase(library)
api = db.new_api
initial = {"My shelf": [["ExampleOnly", "tags", 0]]}
try:
    if mode == "seed":
        prefs["library_path"] = library
        gprefs["toolbar_icon_size"] = "large"
        gprefs["tags_browser_category_icons"] = {"@My shelf": "mine.png"}
        api.set_pref("user_categories", initial)
        (profile / "icons-light.rcc").write_bytes(b"test sentinel")
    else:
        assert set(api.all_field_names("tags")) == {"ruby", "design", "ExampleOnly"}
        cats = api.pref("user_categories")
        if mode == "installed":
            assert cats == dict(initial, Programming=[["ruby", "tags", 0]], Design=[["design", "tags", 0]]), cats
            assert "tags" in api.pref("tag_browser_dont_collapse")
            assert "authors" in api.pref("tag_browser_hidden_categories")
        else:
            assert cats == initial, cats
        assert gprefs["tags_browser_category_icons"]["@My shelf"] == "mine.png"
        if mode == "restored":
            assert (profile / "icons-light.rcc").read_bytes() == b"test sentinel"
            assert not (profile / "icons-any.rcc").exists()
            assert "Compact Library Controls" not in config["plugins"]
            assert gprefs["toolbar_icon_size"] == "large"
            assert "cover_grid_spacing" not in gprefs
        else:
            assert "Compact Library Controls" in config["plugins"]
            assert gprefs["toolbar_icon_size"] == "small"
            assert (profile / "icons-any.rcc").stat().st_size > 0
            assert len(list((profile / "tb_icons").glob("mac-symbols-*.png"))) == 11
            backups = profile / "macos-appearance-backups"
            last = max(backups.glob("before-*"), key=lambda p: p.stat().st_mtime_ns)
            (profile / "last-test-backup").write_text(str(last))
finally:
    db.close()

if mode == "installed":
    from calibre.gui2 import Application, icon_resource_manager
    from qt.core import QResource

    app = Application([])
    assert icon_resource_manager.user_theme_title == "Mac Symbols"
    for line in Path("theme/symbols.txt").read_text().splitlines():
        name = line.split()[0].replace('/', '__')
        for appearance in ("light", "dark"):
            path = f":/icons/calibre-user-any-{appearance}/images/{name}.png"
            assert QResource(path).isValid(), path
