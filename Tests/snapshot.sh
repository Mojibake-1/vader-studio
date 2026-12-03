#!/bin/sh
# Renders every page offscreen to PNG files so the interface can be checked without opening the app.
# Usage: Tests/snapshot.sh [output-dir] [comma-separated shot names]
# It copies the local workspace.json into a temporary folder first, so the real working copy is never changed.
# DEMO=1 renders the synthetic presets from Tests/make-fixtures.py instead of the local workspace.
set -eu
root=$(CDPATH='' cd -P "$(dirname "$0")/.." && pwd)
work="${TMPDIR:-/tmp}/vader-snapshot"
out="${1:-$root/build/snapshots}"
shots="${2:-}"
mkdir -p "$work/ws" "$work/modcache" "$out"
src="$HOME/Library/Application Support/VaderStudio/workspace.json"
demo=""
rm -f "$work/ws/workspace.json"
if [ "${DEMO:-0}" = 1 ]; then
    python3 "$root/Tests/make-fixtures.py" "$work/fixtures"
    demo="$work/fixtures/demo.v4backup"
elif [ -f "$src" ]; then
    cp "$src" "$work/ws/workspace.json"
fi
/usr/bin/xcrun clang -O2 -c "$root/Sources/HIDBridge.c" -o "$work/HIDBridge.o"
/usr/bin/xcrun clang -O2 -c "$root/Sources/WhitePipe.c" -o "$work/WhitePipe.o"
set --
for file in "$root"/Sources/*.swift; do
    case "$file" in */VaderStudioApp.swift) ;; *) set -- "$@" "$file" ;; esac
done
rm -f "$work/snapshot"
# shellcheck disable=SC2086
/usr/bin/xcrun swiftc ${SWIFT_EXTRA:-} -module-cache-path "$work/modcache" -swift-version 5 -Onone -parse-as-library \
    -import-objc-header "$root/Sources/HIDBridge.h" "$@" "$root/Tests/Snapshot.swift" "$work/HIDBridge.o" "$work/WhitePipe.o" \
    -framework IOKit -framework CoreFoundation -framework AppKit -framework Security -o "$work/snapshot" 2>&1 | grep -v "built for newer" || true
[ -x "$work/snapshot" ] || { echo "snapshot: build failed" >&2; exit 1; }
VADER_DEMO="$demo" VADER_ART_DIR="$root/Resources/Art" "$work/snapshot" "$work/ws" "$out" ${shots:+"$shots"}
