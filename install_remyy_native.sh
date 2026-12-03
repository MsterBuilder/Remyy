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
set -e
HERE="$(cd "$(dirname "$0")" && pwd)"
DEST="${1:-$HOME/Applications}"
APP="$DEST/Remyy.app"

for f in remyy_mac.swift remyy.html remyy_server.py; do
  [ -f "$HERE/$f" ] || { echo "Missing $f. Put it in the same folder as this script."; exit 1; }
done
command -v swiftc >/dev/null 2>&1 || { echo "The Swift compiler was not found. Run: xcode-select --install   then run this script again."; exit 1; }
command -v python3 >/dev/null 2>&1 || { echo "python3 was not found. Run: xcode-select --install   then run this script again."; exit 1; }

mkdir -p "$DEST"
# an existing Chrome-based Remyy.app (a shell script launcher) is kept as "Remyy (Chrome).app"
if [ -f "$APP/Contents/MacOS/Remyy" ] && [ "$(head -c 2 "$APP/Contents/MacOS/Remyy")" = "#!" ]; then
  rm -rf "$DEST/Remyy (Chrome).app"
  mv "$APP" "$DEST/Remyy (Chrome).app"
  echo "Kept your old Chrome-based app as: $DEST/Remyy (Chrome).app"
fi

# quit a running native Remyy so its files can be replaced
osascript -e 'tell application id "local.remyy.native" to quit' >/dev/null 2>&1 || true
sleep 0.5

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$HERE/remyy.html" "$HERE/remyy_server.py" "$APP/Contents/Resources/"

echo "Compiling (this takes a few seconds)..."
# build for this Mac's chip and macOS 12 or newer. Without -target, swiftc uses the newest macOS of the installed
# SDK, and a Mac running an older macOS then says "not supported on this Mac".
swiftc -O -target "$(uname -m)-apple-macos12.0" -o "$APP/Contents/MacOS/Remyy" "$HERE/remyy_mac.swift" -framework Cocoa -framework WebKit -framework Speech -framework AVFoundation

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
  <key>CFBundleIdentifier</key><string>local.remyy.native</string>
  <key>CFBundleExecutable</key><string>Remyy</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleVersion</key><string>1</string>
  <key>CFBundleShortVersionString</key><string>1.3.0</string>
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
codesign --force --deep -s - "$APP" >/dev/null 2>&1 || true
touch "$APP"
# make macOS forget anything it cached about an older app at this path (e.g. the Chrome launcher), then re-register
LSREG="/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister"
[ -x "$LSREG" ] && "$LSREG" -f -R -trusted "$APP" >/dev/null 2>&1 || true

echo "Built for: $(uname -m), macOS 12 or newer. This Mac runs macOS $(sw_vers -productVersion)."
echo "Installed: $APP"
echo "Open it from Finder or Spotlight (type Remyy), or drag it to your Dock."
echo "First launch: macOS asks for microphone and camera access. Your Gemini key and settings"
echo "need entering once, because this app keeps its own settings. Your memories carry over."
echo "Quit with Cmd+Q. Full screen: Ctrl+Cmd+F."
