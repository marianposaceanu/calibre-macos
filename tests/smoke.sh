#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
bin="${CALIBRE_APP:-/Applications/calibre.app}/Contents/MacOS"
sandbox=$(mktemp -d "${TMPDIR:-/tmp}/calibre-macos-test.XXXXXXXX")
trap 'rm -r -- "$sandbox"' EXIT
export CALIBRE_CONFIG_DIRECTORY="$sandbox/Test profile"
export DEMO_LIB="$sandbox/Example Library"
mkdir "$CALIBRE_CONFIG_DIRECTORY" "$DEMO_LIB"
"$bin/calibredb" add --with-library "$DEMO_LIB" --empty --title Example --tags 'ruby,design,ExampleOnly'
run_test() {
  # Calibre runs optimized Python, which otherwise strips every assert.
  "$bin/calibre-debug" -c '
import sys
from pathlib import Path
sys.argv = sys.argv[1:]
script = Path(sys.argv[0])
exec(compile(script.read_bytes(), str(script), "exec", optimize=0), {})
' -- "$@"
}
check() {
  run_test tests/check.py "$1"
}
check seed
./install.sh --plugin --library "$DEMO_LIB"
check installed
run_test tests/native_toolbar.py
first=$(cat "$CALIBRE_CONFIG_DIRECTORY/last-test-backup")
./install.sh --with-groups
check installed
./install.sh --restore "$(cat "$CALIBRE_CONFIG_DIRECTORY/last-test-backup")"
check installed
./install.sh --plugin --restore "$first"
check restored
./install.sh
check ui
./install.sh --restore "$(cat "$CALIBRE_CONFIG_DIRECTORY/last-test-backup")"
check restored
echo 'Smoke test passed.'
