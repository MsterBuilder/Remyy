#!/bin/bash
# Builds a signed, notarized Remyy.app zip that other people can download and open without warnings.
#
# One-time setup (see README: "Releasing a download"):
#   * a "Developer ID Application" certificate in your keychain
#   * a Developer ID provisioning profile for com.paulwagner.Remyy (iCloud key-value storage on)
#   * notarization login saved:  xcrun notarytool store-credentials "remyy-notary"
#
# Usage, from the folder with the Remyy files and the Developer ID .provisionprofile:
#   bash release_remyy_mac.sh
#   REMYY_PROFILE=/path/to/DeveloperID.provisionprofile bash release_remyy_mac.sh
# Result: ./release/Remyy-<version>.zip (built in a temporary folder, then copied here)
set -e
HERE="$(cd "$(dirname "$0")" && pwd)"
PROFILE_NAME="${REMYY_NOTARY_PROFILE:-remyy-notary}"
FINAL="$HERE/release"
# Build in a temporary folder outside Desktop/Documents: when those sync to iCloud, macOS keeps attaching hidden
# metadata to files there, and signing then fails with "resource fork, Finder information, or similar detritus".
OUT="$(mktemp -d "${TMPDIR:-/tmp}/remyy_release.XXXXXX")"
VERSION="$(sed -n 's/^const APP_VERSION = "\([0-9.]*\)".*/\1/p' "$HERE/remyy.html" | head -1)"
[ -n "$VERSION" ] || VERSION="dev"

# pick a Developer ID profile (those allow all devices); an explicit REMYY_PROFILE wins
if [ -z "${REMYY_PROFILE:-}" ]; then
  for f in "$HERE"/*.provisionprofile "$HOME"/Downloads/*.provisionprofile; do
    [ -f "$f" ] || continue
    if security cms -D -i "$f" 2>/dev/null | grep -q "<key>ProvisionsAllDevices</key>"; then REMYY_PROFILE="$f"; break; fi
  done
fi
[ -n "${REMYY_PROFILE:-}" ] || { echo "No Developer ID provisioning profile found. Put it next to this script, or set REMYY_PROFILE=..."; exit 1; }
export REMYY_PROFILE

bash "$HERE/install_remyy_native.sh" "$OUT"
APP="$OUT/Remyy.app"
[ -d "$APP" ] || { echo "Build failed."; exit 1; }
codesign --verify --deep --strict "$APP" || { echo "The app is not signed correctly."; exit 1; }
codesign -dv "$APP" 2>&1 | grep -q "flags=.*runtime" || { echo "Not a release build (no hardened runtime). Is the profile a Developer ID profile, with its certificate in your keychain?"; exit 1; }

ZIP="$OUT/Remyy-$VERSION.zip"
echo "Sending to Apple for notarization (usually a few minutes)..."
ditto -c -k --norsrc --keepParent "$APP" "$OUT/submit.zip"
xcrun notarytool submit "$OUT/submit.zip" --keychain-profile "$PROFILE_NAME" --wait
rm -f "$OUT/submit.zip"
xcrun stapler staple "$APP"
xcrun stapler validate "$APP"
spctl -a -vv -t exec "$APP" || true
ditto -c -k --norsrc --keepParent "$APP" "$ZIP"
mkdir -p "$FINAL"; rm -f "$FINAL/Remyy-$VERSION.zip"; cp -X "$ZIP" "$FINAL/"
rm -rf "$OUT"
echo
echo "Done: $FINAL/Remyy-$VERSION.zip"
echo "Upload it to your GitHub Release. People unzip it, drag Remyy.app to Applications and open it."
