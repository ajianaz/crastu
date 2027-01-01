#!/bin/sh
# Makes build/Crastu-<version>.dmg for users: builds the app, signs it with a Developer ID, and has
# Apple notarise it. Publishes nothing. docs/RELEASING.md has the steps around it.
#
# Usage: CRASTU_SIGN_ID="Developer ID Application: Name (TEAMID)" CRASTU_NOTARY_PROFILE=name \
#            sh scripts/release-mac.sh
#   CRASTU_SIGN_ID         a Developer ID Application identity in the keychain: its name or its SHA-1
#   CRASTU_NOTARY_PROFILE  what `xcrun notarytool store-credentials <name>` saved
#   BLOOD                  the compiler (default: blood on PATH)
# The version is VERSION in apps/crastu/start.blood: the update check compares it with the tag.
set -eu

die() { echo "release-mac: $*" >&2; exit 1; }

[ $# -eq 0 ] || { echo "usage: sh scripts/release-mac.sh (settings are environment variables)" >&2; exit 2; }
[ "$(uname -s)" = Darwin ] || die "this script needs macOS"
sign_id=${CRASTU_SIGN_ID:-}
profile=${CRASTU_NOTARY_PROFILE:-}
[ -n "$sign_id" ] || die "set CRASTU_SIGN_ID to a Developer ID Application identity (security find-identity -v -p codesigning)"
[ -n "$profile" ] || die "set CRASTU_NOTARY_PROFILE to a profile made with: xcrun notarytool store-credentials <name>"

cd "$(dirname "$0")/.."
version=$(sed -n 's/^pub const VERSION: str = "\(.*\)"$/\1/p' apps/crastu/start.blood)
case "$version" in
    "" | *[!0-9.]*) die "VERSION in apps/crastu/start.blood must be digits and dots, not '$version'" ;;
esac
[ -z "${CRASTU_VERSION:-}" ] || [ "$CRASTU_VERSION" = "$version" ] ||
    die "CRASTU_VERSION is $CRASTU_VERSION, but the program says $version: change apps/crastu/start.blood instead"
[ -z "$(git status --porcelain)" ] || die "commit or remove the changes first: a release is built from a commit"

# Ask before the long build. Only a Developer ID Application identity can be notarised.
found=$(security find-identity -v -p codesigning | grep -F "$sign_id" || true)
case "$found" in
    *"Developer ID Application:"*) ;;
    "") die "the keychain has no valid identity '$sign_id'" ;;
    *) die "'$sign_id' is not a Developer ID Application identity" ;;
esac
xcrun notarytool history --keychain-profile "$profile" > /dev/null ||
    die "Apple's notary service did not accept the profile '$profile' (see the lines above)"

CRASTU_VERSION=$version CRASTU_SIGN_ID=$sign_id sh scripts/bundle-mac.sh

app=build/Crastu.app
dmg=build/Crastu-$version.dmg
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

# Notarising asks for the hardened runtime and a timestamp, and the hardened runtime closes the
# microphone without this entitlement.
cat > "$work/app.entitlements" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0">
<dict>
    <key>com.apple.security.device.audio-input</key><true/>
</dict>
</plist>
PLIST
plutil -lint "$work/app.entitlements" > /dev/null
# Inner code first. The libraries need the same identity as the program, or it may not load them.
for lib in "$app"/Contents/Frameworks/*.dylib; do
    codesign --force --options runtime --timestamp --sign "$sign_id" "$lib"
done
codesign --force --options runtime --timestamp --entitlements "$work/app.entitlements" --sign "$sign_id" "$app"
codesign --verify --deep --strict "$app" || die "the signature does not verify"
"$app/Contents/MacOS/crastu" --smoke || die "the signed program failed its smoke run"

mkdir "$work/image"
cp -R "$app" "$work/image/Crastu.app"
ln -s /Applications "$work/image/Applications"
rm -f "$dmg"
hdiutil create -volname Crastu -srcfolder "$work/image" -format UDZO "$dmg"
codesign --timestamp --sign "$sign_id" "$dmg"

# `submit --wait` can end with 0 for a refused file, so the answer is read.
xcrun notarytool submit "$dmg" --keychain-profile "$profile" --wait | tee "$work/answer"
grep -q "status: Accepted" "$work/answer" ||
    die "Apple did not accept it. Read why: xcrun notarytool log <id above> --keychain-profile $profile"
xcrun stapler staple "$dmg"
xcrun stapler validate "$dmg"
spctl --assess --type open --context context:primary-signature --verbose "$dmg" || die "macOS would block the image"
spctl --assess --type execute --verbose "$app" || die "macOS would block the app"

shasum -a 256 "$dmg"
echo "release-mac: $dmg"
