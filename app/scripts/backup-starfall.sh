#!/bin/bash
# Keep rollback copies out of Launch Services. No installed files are modified.
set -euo pipefail
umask 077
src=/Applications/Starfall/Starfall.app
out="${1:?Pass a directory for Starfall zip backups}"
test "$(plutil -extract CFBundleIdentifier raw "$src/Contents/Info.plist")" = local.starfall.desktop
codesign --verify --deep --strict "$src"
mkdir -p "$out"
tmp=$(mktemp -d "$out/.verify.XXXXXXXX")
trap 'rm -rf "$tmp"' EXIT
dest="$out/Starfall-$(date -u +%Y%m%dT%H%M%SZ).zip"
test ! -e "$dest"
ditto -c -k --sequesterRsrc --keepParent "$src" "$tmp/Starfall.zip"
ditto -x -k "$tmp/Starfall.zip" "$tmp/extract"
copy="$tmp/extract/Starfall.app"
codesign --verify --deep --strict "$copy"
cmp "$src/Contents/MacOS/Starfall" "$copy/Contents/MacOS/Starfall"
mv "$tmp/Starfall.zip" "$dest"
printf '%s\n' "$dest"
