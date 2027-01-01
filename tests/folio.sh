#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
sandbox=$(mktemp -d "${TMPDIR:-/tmp}/folio-test.XXXXXXXX")
trap 'rm -r -- "$sandbox"' EXIT
export HOME="$sandbox/Test Home"
export CALIBRE_CONFIG_DIRECTORY="$HOME/Test profile"
app="$HOME/Applications/Folio.app"
mkdir -p "$HOME/Applications"

for options in '--folio --plugin' '--plugin --folio' '--folio --with-groups'; do
  if ./install.sh $options >/dev/null 2>&1; then
    echo "Unexpectedly accepted $options" >&2
    exit 1
  else
    [[ $? == 2 ]]
  fi
done

# Protect an unrelated application with the same name.
mkdir "$app"
if ./install.sh --folio >"$sandbox/collision.log" 2>&1; then
  exit 1
fi
grep -q 'Another file or app' "$sandbox/collision.log"
rmdir "$app"

./install.sh --folio
codesign --verify --strict "$app"
[[ -x "$app/Contents/MacOS/Folio" && -s "$app/Contents/Resources/Folio.icns" ]]
cmp folio/Resources/bridge.py "$app/Contents/Resources/bridge.py"
[[ ! -e "$CALIBRE_CONFIG_DIRECTORY" ]]

cd folio
xcrun swiftc Sources/Library.swift Tests/Opening.swift -o "$sandbox/opening"
"$sandbox/opening"
# Exercise the real Swift launcher with a probe in the test executable's bundle.
cp Tests/worker_probe.py "$sandbox/bridge.py"
xcrun swiftc Sources/Library.swift Tests/Worker.swift -o "$sandbox/launcher"
"$sandbox/launcher"
python3 Tests/bridge_test.py
echo 'Folio smoke test passed.'
