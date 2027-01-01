#!/bin/bash
set -euo pipefail
umask 077
export CALLER_DIR="$PWD"
cd "$(dirname "$0")"

usage() {
  cat <<'HELP'
Usage: ./install.sh --folio
       ./install.sh [--plugin] [--with-groups | --library PATH | --restore BACKUP]
  --folio          Build and install the native app in ~/Applications.
  --plugin         Apply the Mac appearance and compact controls (default).
  --with-groups    Also group existing tags in the current library.
  --library PATH   Do the same for the library folder at PATH.
  --restore BACKUP Restore a previous installation from its backup folder.
Quit Calibre and its server for plugin changes. Quit Folio before updating it.
HELP
}

if [[ ${1:-} == --plugin ]]; then
  shift
  case "${1:-}" in
    ""|--with-groups|--library|--restore) ;;
    *) usage >&2; exit 2 ;;
  esac
fi

case "${1:-}" in
  "") [[ $# == 0 ]] || exit 2 ;;
  --folio|--with-groups) [[ $# == 1 ]] || { usage; exit 2; } ;;
  --library|--restore) [[ $# == 2 && -n "${2:-}" ]] || { usage; exit 2; } ;;
  -h|--help) usage; exit 0 ;;
  *) usage >&2; exit 2 ;;
esac
CALIBRE_BIN="${CALIBRE_APP:-/Applications/calibre.app}/Contents/MacOS"
if [[ $(uname -s) != Darwin || ! -x "$CALIBRE_BIN/calibre-debug" ]]; then
  echo 'Install Calibre for macOS or set CALIBRE_APP to its .app path.' >&2
  exit 1
fi
if [[ ${1:-} == --folio ]]; then
  exec ./folio/scripts/install.sh
fi
if pgrep -ix 'calibre|calibre-server|calibre-debug' >/dev/null; then
  echo 'Quit Calibre and its standalone server, then run this command again.' >&2
  exit 1
fi
work=$(mktemp -d "${TMPDIR:-/tmp}/calibre-macos.XXXXXXXX")
trap 'rm -r -- "$work"' EXIT
export BUILD_DIR="$work"
if [[ ${1:-} != --restore ]]; then
  echo 'Building Mac Symbols locally…'
  xcrun swift theme/render.swift "$work"
  if [[ $(sw_vers -productVersion | cut -d. -f1) -ge 26 ]]; then
    echo 'Building native AppKit controls…'
    if ! xcrun swift native/Toolbar.swift "$work"; then
      echo 'Native controls unavailable. Using the Qt toolbar.' >&2
      rm -f "$work/Toolbar.archive" "$work/Toolbar.json"
    fi
  fi
fi
"$CALIBRE_BIN/calibre-debug" -e setup_theme.py -- "$@"
