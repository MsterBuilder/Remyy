#!/bin/bash
# Builds the native Remyy.app: its own window and Dock icon, no Chrome needed.
#
# Usage (Terminal, from the folder holding these files):
#   bash install_remyy_native.sh                 -> installs to ~/Applications/Remyy.app
#   bash install_remyy_native.sh /Applications   -> installs for all users (may need sudo)
#
# Needs next to this script: remyy_mac.swift, remyy.html, remyy_server.py, remyy_icon.png (icon is optional).
# Needs Apple's Command Line Tools (for the Swift compiler). If missing: xcode-select --install
# Re-run it any time you update these files.
#
# Optional: share Remyy's memory with the iPhone app through iCloud. Put the Mac provisioning profile for
# com.paulwagner.Remyy (a .provisionprofile file from developer.apple.com > Profiles) next to this script, or in ~/Downloads.
# The script then signs the app with your Apple Development certificate and turns the sync on. See README: "iCloud memory".
# Without a profile the app is built exactly as before and keeps its memory on this Mac only.
set -e
HERE="$(cd "$(dirname "$0")" && pwd)"
DEST="${1:-$HOME/Applications}"
APP="$DEST/Remyy.app"

for f in remyy_mac.swift remyy.html remyy_server.py; do
  [ -f "$HERE/$f" ] || { echo "Missing $f. Put it in the same folder as this script."; exit 1; }
done
command -v swiftc >/dev/null 2>&1 || { echo "The Swift compiler was not found. Run: xcode-select --install   then run this script again."; exit 1; }
command -v python3 >/dev/null 2>&1 || { echo "python3 was not found. Run: xcode-select --install   then run this script again."; exit 1; }

# ---------- optional: iCloud memory sync (needs your provisioning profile) ----------
BUNDLE_ID="local.remyy.native"; SIGN_ID=""; PROFILE=""; TEAM=""; KVID=""; RELEASE=""
if [ -n "${REMYY_PROFILE:-}" ]; then PROFILE="$REMYY_PROFILE"; else
  for f in "$HERE"/*.provisionprofile "$HOME"/Downloads/*.provisionprofile; do [ -f "$f" ] && PROFILE="$f" && break; done
fi
if [ -n "$PROFILE" ]; then
  PINFO="$(python3 - "$PROFILE" <<'PY'
import sys, subprocess, plistlib, hashlib, re
try:
    raw = subprocess.run(["security", "cms", "-D", "-i", sys.argv[1]], capture_output=True, check=True).stdout
    p = plistlib.loads(raw)
    ent = p.get("Entitlements", {})
    app = ent.get("com.apple.application-identifier", "")
    team = ent.get("com.apple.developer.team-identifier", "")
    fp = {hashlib.sha1(c).hexdigest().upper() for c in p.get("DeveloperCertificates", [])}
    ids = subprocess.run(["security", "find-identity", "-v", "-p", "codesigning"], capture_output=True, text=True).stdout
    sign = next((m.group(1) for m in re.finditer(r"\)\s+([0-9A-F]{40})\s+\"", ids) if m.group(1) in fp), "")
    print(team + "|" + app[len(team) + 1:] + "|" + sign + "|" + ("1" if p.get("ProvisionsAllDevices") else ""))
except Exception:
    print("|||")
PY
)"
  TEAM="${PINFO%%|*}"; R1="${PINFO#*|}"; PB="${R1%%|*}"; R2="${R1#*|}"; SIGN_ID="${R2%%|*}"; RELEASE="${R2#*|}"
  if [ -n "$TEAM" ] && [ -n "$PB" ] && [ -n "$SIGN_ID" ]; then
    BUNDLE_ID="$PB"; KVID="$TEAM.com.paulwagner.Remyy"
    echo "iCloud memory: using profile $(basename "$PROFILE") (team $TEAM, app $PB)."
    [ -n "$RELEASE" ] && echo "This is a Developer ID profile: building a release (hardened runtime, ready for notarization)."
    [ "$PB" = "com.paulwagner.Remyy" ] || echo "Note: the profile is for $PB, not com.paulwagner.Remyy. Syncing with the iPhone needs the same app ID."
  else
    PROFILE=""
    echo "iCloud memory: found a profile but no matching signing certificate in your keychain, so it was skipped."
    echo "  (Open Xcode > Settings > Accounts > Manage Certificates and add an Apple Development certificate, then re-run.)"
  fi
fi

mkdir -p "$DEST"
# an existing Chrome-based Remyy.app (a shell script launcher) is kept as "Remyy (Chrome).app"
if [ -f "$APP/Contents/MacOS/Remyy" ] && [ "$(head -c 2 "$APP/Contents/MacOS/Remyy")" = "#!" ]; then
  rm -rf "$DEST/Remyy (Chrome).app"
  mv "$APP" "$DEST/Remyy (Chrome).app"
  echo "Kept your old Chrome-based app as: $DEST/Remyy (Chrome).app"
fi

# quit a running native Remyy so its files can be replaced
for id in local.remyy.native "$BUNDLE_ID"; do osascript -e "tell application id \"$id\" to quit" >/dev/null 2>&1 || true; done
sleep 0.5

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$HERE/remyy.html" "$HERE/remyy_server.py" "$APP/Contents/Resources/"

echo "Compiling (this takes a few seconds)..."
# build for this Mac's chip and macOS 12 or newer. Without -target, swiftc uses the newest macOS of the installed
# SDK, and a Mac running an older macOS then says "not supported on this Mac".
swiftc -O -target "$(uname -m)-apple-macos12.0" -o "$APP/Contents/MacOS/Remyy" "$HERE/remyy_mac.swift" -framework Cocoa -framework WebKit -framework Speech -framework AVFoundation -framework Security

# ---------- icon ----------
ICON_KEY=""
if [ -f "$HERE/remyy_icon.png" ] && command -v sips >/dev/null 2>&1 && command -v iconutil >/dev/null 2>&1; then
  SET="$(mktemp -d)/Remyy.iconset"; mkdir -p "$SET"
  for s in 16 32 128 256 512; do
    sips -z $s $s "$HERE/remyy_icon.png" --out "$SET/icon_${s}x${s}.png" >/dev/null
    sips -z $((s*2)) $((s*2)) "$HERE/remyy_icon.png" --out "$SET/icon_${s}x${s}@2x.png" >/dev/null
  done
  iconutil -c icns "$SET" -o "$APP/Contents/Resources/Remyy.icns" && ICON_KEY="<key>CFBundleIconFile</key><string>Remyy</string>"
fi

# ---------- Info.plist ----------
cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleInfoDictionaryVersion</key><string>6.0</string>
  <key>CFBundleDevelopmentRegion</key><string>en</string>
  <key>CFBundleSupportedPlatforms</key><array><string>MacOSX</string></array>
  <key>NSPrincipalClass</key><string>NSApplication</string>
  <key>LSApplicationCategoryType</key><string>public.app-category.productivity</string>
  <key>CFBundleName</key><string>Remyy</string>
  <key>CFBundleDisplayName</key><string>Remyy</string>
  <key>CFBundleIdentifier</key><string>$BUNDLE_ID</string>
  <key>CFBundleExecutable</key><string>Remyy</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleVersion</key><string>1</string>
  <key>CFBundleShortVersionString</key><string>1.6.0</string>
  <key>LSMinimumSystemVersion</key><string>12.0</string>
  <key>NSHighResolutionCapable</key><true/>
  <key>NSMicrophoneUsageDescription</key><string>Remyy listens to you through the microphone.</string>
  <key>NSSpeechRecognitionUsageDescription</key><string>Remyy listens for its name while it is on standby, so you can wake it by voice.</string>
  <key>NSCameraUsageDescription</key><string>Remyy can see through your camera when you switch it on.</string>
  <key>NSAppleEventsUsageDescription</key><string>Remyy controls Calendar, Reminders, Notes and music players when you ask it to.</string>
  <key>NSAppTransportSecurity</key><dict><key>NSAllowsLocalNetworking</key><true/></dict>
  $ICON_KEY
</dict></plist>
PLIST

xattr -cr "$APP" 2>/dev/null || true
SIGNED_ICLOUD=0
if [ -n "$SIGN_ID" ]; then
  ENT="$(mktemp -d)/ent.plist"
  SIGN_FLAGS=""; RELEASE_ENTS=""
  if [ -n "$RELEASE" ]; then       # the hardened runtime (needed for notarization) blocks mic, camera and app control unless allowed
    SIGN_FLAGS="--options runtime --timestamp"
    RELEASE_ENTS='  <key>com.apple.security.device.audio-input</key><true/>
  <key>com.apple.security.device.camera</key><true/>
  <key>com.apple.security.automation.apple-events</key><true/>'
  fi
  cat > "$ENT" <<ENTS
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>com.apple.application-identifier</key><string>$TEAM.$BUNDLE_ID</string>
  <key>com.apple.developer.team-identifier</key><string>$TEAM</string>
  <key>com.apple.developer.ubiquity-kvstore-identifier</key><string>$KVID</string>
$RELEASE_ENTS
</dict></plist>
ENTS
  cp -X "$PROFILE" "$APP/Contents/embedded.provisionprofile"
  xattr -cr "$APP" 2>/dev/null || true       # downloaded files carry Finder/quarantine metadata that strict signing rejects
  if codesign --force --deep $SIGN_FLAGS -s "$SIGN_ID" --entitlements "$ENT" "$APP" >/dev/null 2>&1 && codesign --verify --deep "$APP" >/dev/null 2>&1; then
    SIGNED_ICLOUD=1
  else
    echo "Signing with your certificate failed, so this build is not signed for iCloud. Falling back to a local build."
    rm -f "$APP/Contents/embedded.provisionprofile"
    sed -i '' "s|<string>$BUNDLE_ID</string>|<string>local.remyy.native</string>|" "$APP/Contents/Info.plist"
    BUNDLE_ID="local.remyy.native"
  fi
  rm -f "$ENT"
fi
[ "$SIGNED_ICLOUD" = 1 ] || codesign --force --deep -s - "$APP" >/dev/null 2>&1 || true
touch "$APP"
# make macOS forget anything it cached about an older app at this path (e.g. the Chrome launcher), then re-register
LSREG="/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister"
[ -x "$LSREG" ] && "$LSREG" -f -R -trusted "$APP" >/dev/null 2>&1 || true

echo "Built for: $(uname -m), macOS 12 or newer. This Mac runs macOS $(sw_vers -productVersion)."
echo "Installed: $APP"
echo "Open it from Finder or Spotlight (type Remyy), or drag it to your Dock."
echo "First launch: macOS asks for microphone and camera access. Your Gemini key and settings"
echo "need entering once, because this app keeps its own settings. Your memories carry over."
if [ "$SIGNED_ICLOUD" = 1 ]; then
  echo "iCloud memory: ON. Memory now syncs with the iPhone app. Be signed in to iCloud on this Mac (System Settings > Apple ID)."
  echo "Because the app ID changed, macOS asks for microphone/camera/speech access again and the Gemini key needs entering once."
else
  echo "iCloud memory: off (memory stays on this Mac). See README: iCloud memory."
fi
echo "Quit with Cmd+Q. Full screen: Ctrl+Cmd+F."
