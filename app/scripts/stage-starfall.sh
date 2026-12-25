#!/bin/bash
# Reuse a installed Freefall 0.3.1 runtime with matching bundled dependencies.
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
cp app/Resources/{Starfall-Claude.command,starfall_mcp.py,starfall_check.py} "$dest/Contents/Resources/"
cp LICENSE "$dest/Contents/Resources/Freefall-LICENSE.txt"
for f in app_status.py calculator.py instant.py audio/utterance.py audio/local_speech.py audio/early.py brain/loop.py brain/prompt.py server/__init__.py server/session.py server/claude_code.py server/dispatch.py elements.py open_links.py cli.py config.py providers/__init__.py providers/openai_responses.py providers/chatgpt.py providers/chatgpt_plan.py safety/gate.py; do
 cp "src/freefall/$f" "$dest/Contents/Resources/brain/python/lib/python3.13/site-packages/freefall/$f"
done
# The upstream embedded runtime ships unchecked precompiled modules.
runtime="$dest/Contents/Resources/brain/python"
"$runtime/bin/python3" -m compileall -f -q --invalidation-mode checked-hash "$runtime/lib/python3.13/site-packages/freefall/"{app_status.py,calculator.py,instant.py,audio/utterance.py,audio/local_speech.py,audio/early.py,brain/loop.py,brain/prompt.py,server/__init__.py,server/session.py,server/claude_code.py,server/dispatch.py,elements.py,open_links.py,cli.py,config.py,providers/__init__.py,providers/openai_responses.py,providers/chatgpt.py,providers/chatgpt_plan.py,safety/gate.py}
# Sign only staged bundles. The key must already exist in this user's keychain.
identity=$(security find-certificate -c 'Starfall Local Development' -Z | awk '/SHA-1 hash:/ {print $NF;exit}')
app/scripts/sign-starfall.sh "$dest" "$identity"
