#!/bin/bash
# Build dist/Starfall-<version>-arm64.dmg: Starfall.app with a fresh Python and
# the locked packages inside, for Apple silicon Macs on macOS 14 or later.
#
#   scripts/build_starfall_dmg.sh
#
# Needs Swift 6, Python 3.11+, the network, and the "Starfall Local Development"
# certificate in the keychain. That certificate is not Apple's, so Gatekeeper
# blocks the first start on other Macs (README, 설치). It is used instead of an
# ad-hoc signature because macOS then keeps the app's permissions after an update.
# Uploads nothing.
set -euo pipefail
cd "$(dirname "$0")/.."
[ "$(uname -m)" = arm64 ] || { echo "error: the bundled Python is Apple silicon only" >&2; exit 1; }
PYTHON=${PYTHON:-python3}  # 3.11 or later
identity=$(security find-certificate -c 'Starfall Local Development' -Z | awk '/SHA-1 hash:/ {print $NF;exit}')
work=build/starfall-dmg
app="$work/root/Starfall.app"
res="$app/Contents/Resources"
rm -rf "$work/root"
mkdir -p "$app/Contents/MacOS" "$res" dist

swift build -c release --product FreefallApp --package-path app
cp "$(swift build -c release --package-path app --show-bin-path)/FreefallApp" "$app/Contents/MacOS/Starfall"
strip -S "$app/Contents/MacOS/Starfall"  # debug symbols carry this machine's paths
cp app/Resources/Starfall-Info.plist "$app/Contents/Info.plist"
printf 'APPL????' > "$app/Contents/PkgInfo"
cp app/Resources/Starfall.icns "$res/AppIcon.icns"
cp -R app/Resources/{en,ko}.lproj "$res/"
cp app/Resources/{Starfall-Claude.command,starfall_mcp.py} src/freefall/model_picks.json "$res/"
cp LICENSE "$res/Freefall-LICENSE.txt"

"$PYTHON" scripts/dmg_brain.py stage --app "$app" --cache "$work/cache"
"$PYTHON" scripts/dmg_brain.py sign --app "$app" --work "$work"
app/scripts/sign-starfall.sh "$app" "$identity"
"$PYTHON" scripts/dmg_brain.py leaks --app "$app"

ln -s /Applications "$work/root/Applications"
name="Starfall-$(plutil -extract CFBundleShortVersionString raw "$app/Contents/Info.plist")-arm64.dmg"
hdiutil create -quiet -volname Starfall -srcfolder "$work/root" -fs APFS -format ULMO -ov "dist/$name"
hdiutil verify -quiet "dist/$name"
(cd dist && shasum -a 256 "$name" | tee "$name.sha256")
scripts/check_dmg.sh "dist/$name"
