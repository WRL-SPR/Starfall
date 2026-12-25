#!/bin/bash
# Reuse the Python runtime of an installed Freefall 0.3.1 or Starfall.
set -euo pipefail
cd "$(dirname "$0")/../.."
source_app="$1"
dest="$2"
binary="$3"
test ! -e "$dest"
test -f "$binary"
ditto "$source_app" "$dest"
cp "$binary" "$dest/Contents/MacOS/Starfall"
if test -f "$dest/Contents/MacOS/Freefall"; then
    mv "$dest/Contents/MacOS/Freefall" "$(dirname "$dest")/previous-engine-$$"
fi
cp app/Resources/Starfall-Info.plist "$dest/Contents/Info.plist"
cp app/Resources/Starfall.icns "$dest/Contents/Resources/AppIcon.icns"
for lang in en ko; do
    ditto "app/Resources/$lang.lproj" "$dest/Contents/Resources/$lang.lproj"
done
cp app/Resources/{Starfall-Claude.command,starfall_mcp.py} "$dest/Contents/Resources/"
rm -f "$dest/Contents/Resources/starfall_check.py"  # in apps staged before it was removed
cp LICENSE "$dest/Contents/Resources/Freefall-LICENSE.txt"
runtime="$dest/Contents/Resources/brain/python"
package="$runtime/lib/python3.13/site-packages/freefall"
test -d "$package"
rsync -a --delete --exclude __pycache__ --exclude .DS_Store src/freefall/ "$package/"
# The packages the brain imports, at the locked versions; needs uv, and the network when one changed.
uv pip install --quiet --no-config --python "$runtime/bin/python3" --break-system-packages \
    --require-hashes --no-deps --only-binary :all: -r scripts/brain-lock.txt
# The upstream embedded runtime ships unchecked precompiled modules.
"$runtime/bin/python3" -m compileall -f -q --invalidation-mode checked-hash "$(dirname "$package")"
# Sign only staged bundles. The key must already exist in this user's keychain.
identity=$(security find-certificate -c 'Starfall Local Development' -Z | awk '/SHA-1 hash:/ {print $NF;exit}')
app/scripts/sign-starfall.sh "$dest" "$identity"
