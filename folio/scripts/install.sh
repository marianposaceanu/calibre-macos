#!/bin/bash
# Called by the repository installer after it verifies Calibre is present.
set -euo pipefail
umask 077
cd "$(dirname "$0")/.."

if [[ $(sw_vers -productVersion | cut -d. -f1) -lt 27 ]]; then
  echo 'Folio requires macOS 27 or later.' >&2
  exit 1
fi

apps="$HOME/Applications"
target="$apps/Folio.app"
if [[ -e "$target" || -L "$target" ]]; then
  bundle_id=$(plutil -extract CFBundleIdentifier raw "$target/Contents/Info.plist" 2>/dev/null || true)
  if [[ -L "$target" || "$bundle_id" != com.marianposaceanu.Folio ]]; then
    echo "Another file or app already uses $target. Move it before installing Folio." >&2
    exit 1
  fi
  if pgrep -ix Folio >/dev/null; then
    echo 'Quit Folio before updating it.' >&2
    exit 1
  fi
fi

mkdir -p "$apps"
stage=$(mktemp -d "$apps/.folio-install.XXXXXXXX")
trap 'rm -r -- "$stage"' EXIT
echo "Building Folio…"
FOLIO_OUTPUT="$stage/Folio.app" ./scripts/build.sh >/dev/null

# Keep the last working bundle until the new one has been built and verified.
backup=
if [[ -d "$target" ]]; then
  mkdir -p "$HOME/Backups"
  backup=$(mktemp -d "$HOME/Backups/Folio-XXXXXXXX")
  mv "$target" "$backup/Folio.app"
  echo "Previous app saved in $backup"
fi
if ! mv "$stage/Folio.app" "$target"; then
  if [[ -n ${backup:-} && ! -e "$target" ]]; then
    mv "$backup/Folio.app" "$target"
  fi
  exit 1
fi
echo "Installed $target"
