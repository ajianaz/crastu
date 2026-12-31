#!/bin/sh
# Builds build/Crastu.app from apps/crastu in release mode and signs it. Installs nothing and does
# not notarise. Written for the tools macOS ships (bash 3.2 as sh, BSD userland).
#
# Usage: sh scripts/bundle-mac.sh [--smoke]     --smoke: also run the bundled program with --smoke
# Environment:
#   CRASTU_SIGN_ID  codesign identity. Without it the signature is ad hoc, and macOS asks for the
#                   microphone and accessibility permissions again after every build.
#   CRASTU_VERSION  CFBundleShortVersionString (default 0.0.0)
#   BLOOD           the compiler (default: blood on PATH)
set -eu

die() { echo "bundle-mac: $*" >&2; exit 1; }

smoke=0
for arg in "$@"; do
    case "$arg" in
        --smoke) smoke=1 ;;
        *) echo "usage: sh scripts/bundle-mac.sh [--smoke]" >&2; exit 2 ;;
    esac
done
[ "$(uname -s)" = Darwin ] || die "this script needs macOS"

cd "$(dirname "$0")/.."
version=${CRASTU_VERSION:-0.0.0}
case "$version" in
    "" | *[!0-9.]*) die "CRASTU_VERSION must be digits and dots, not '$version'" ;;
esac
MACOSX_DEPLOYMENT_TARGET=15.0
export MACOSX_DEPLOYMENT_TARGET
app=build/Crastu.app
macos=$app/Contents/MacOS

rm -rf "$app"
mkdir -p "$macos"
# A store of its own: the gate runs lint and tests at the same time.
"${BLOOD:-blood}" --db build/store build crastu.main --release -o "$macos/crastu"

# The DTD address is a fixed name that every plist carries; nothing is fetched from it.
cat > "$app/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!-- cora-ignore: sec-hardcoded-url -->
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key><string>en</string>
    <key>CFBundleExecutable</key><string>crastu</string>
    <key>CFBundleIdentifier</key><string>dev.crastu.desktop</string>
    <key>CFBundleInfoDictionaryVersion</key><string>6.0</string>
    <key>CFBundleName</key><string>Crastu</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>CFBundleShortVersionString</key><string>$version</string>
    <key>CFBundleVersion</key><string>$version</string>
    <key>LSMinimumSystemVersion</key><string>15.0</string>
    <key>LSUIElement</key><true/>
    <key>NSHighResolutionCapable</key><true/>
    <key>NSMicrophoneUsageDescription</key><string>Crastu records your voice while you hold the dictation key and turns it into text on this Mac.</string>
</dict>
</plist>
PLIST
plutil -lint "$app/Contents/Info.plist" > /dev/null

vendor=native/sherpa/vendor/lib
if [ -d "$vendor" ]; then
    mkdir -p "$macos/lib"
    # -R without -L keeps the version links between libraries.
    for lib in "$vendor"/*.dylib; do
        cp -R "$lib" "$macos/lib/" || die "could not copy $lib"
    done
fi

# Inner code first: the app's signature covers it. No hardened runtime: only notarising needs it,
# and it would need a microphone entitlement.
sign_id=${CRASTU_SIGN_ID:--}
if [ -d "$macos/lib" ]; then
    find "$macos/lib" -type f -name '*.dylib' -exec codesign --force --timestamp=none --sign "$sign_id" {} +
fi
codesign --force --timestamp=none --sign "$sign_id" "$app"
codesign --verify --deep --strict "$app" || die "the signature does not verify"

if [ "$smoke" = 1 ]; then
    "$macos/crastu" --smoke || die "the bundled program failed its smoke run"
fi
echo "bundle-mac: $app"
