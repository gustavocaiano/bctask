#!/bin/bash
# Install an actual Sparkle update between two disposable copies on the CI Mac.
set -euo pipefail
cd "$(dirname "$0")/.."
work=$(mktemp -d)
server_pid=
cleanup() {
    if [[ -n "$server_pid" ]]; then kill "$server_pid" 2>/dev/null || true; fi
    rm -rf "$work"
}
trap cleanup EXIT

mkdir -p "$work/installed" "$work/feed"
installed="$work/installed/BCTask.app"
candidate="$work/BCTask.app"
ditto .build/BCTask.app "$installed"
ditto .build/BCTask.app "$candidate"

# The runner uses a disposable signing key. Production keys are only used by
# the tag publication job, after the test job passes.
umask 077
pub=$(swift -e '
import CryptoKit
import Foundation
let key = Curve25519.Signing.PrivateKey()
try key.rawRepresentation.base64EncodedData().write(to: URL(fileURLWithPath: CommandLine.arguments[1]))
print(key.publicKey.rawRepresentation.base64EncodedString())
' "$work/key")

python3 -u -m http.server 0 --bind 127.0.0.1 --directory "$work/feed" > "$work/http.log" 2>&1 &
server_pid=$!
for ((i=0; i<50; i++)); do
    port=$(sed -nE 's/.* port ([0-9]+) .*/\1/p' "$work/http.log" | head -1)
    [[ -n "$port" ]] && break
    sleep 0.1
done
: "${port:?Update fixture HTTP server did not start}"
base="http://127.0.0.1:$port"
for bundle in "$installed" "$candidate"; do
    plist="$bundle/Contents/Info.plist"
    plutil -replace CFBundleIdentifier -string com.bctask.ci.update "$plist"
    plutil -replace SUPublicEDKey -string "$pub" "$plist"
    plutil -replace SUFeedURL -string "$base/appcast.xml" "$plist"
done
plutil -replace CFBundleVersion -string 1 "$installed/Contents/Info.plist"
plutil -replace CFBundleVersion -string 2 "$candidate/Contents/Info.plist"
codesign --force --sign - "$installed"
codesign --force --sign - "$candidate"
ditto -c -k --sequesterRsrc --keepParent "$candidate" "$work/feed/BCTask.zip"
.build/artifacts/sparkle/Sparkle/bin/generate_appcast --ed-key-file "$work/key" --maximum-deltas 0 \
    --download-url-prefix "$base/" "$work/feed"

# Build the upstream command-line driver against the exact embedded framework.
# It drives the same downloader, signature checks and installer as the app menu.
sources=.build/checkouts/Sparkle/sparkle-cli
frameworks="$installed/Contents/Frameworks"
clang -fobjc-arc '-DSPU_OBJC_DIRECT=__attribute__((objc_direct))' \
    '-DSPU_OBJC_DIRECT_MEMBERS=__attribute__((objc_direct_members))' \
    -F "$frameworks" -framework Sparkle -framework Cocoa \
    -Wl,-rpath,"$frameworks" "$sources"/*.m -o "$work/check-update"
"$work/check-update" "$installed" --check-immediately --verbose
test "$(plutil -extract CFBundleVersion raw "$installed/Contents/Info.plist")" = 2
codesign --verify --deep --strict "$installed"
echo "Sparkle installed the signed archive and advanced the app from build 1 to 2."
