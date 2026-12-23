#!/bin/bash
# Builds and signs build/Vox.app.
#   scripts/build-app.sh            build
#   scripts/build-app.sh --install  build, copy to /Applications and open it
# Signs with your Apple Development certificate, or ad hoc if you have none. With ad hoc signing, macOS asks
# for the microphone and keychain again after each build.
set -euo pipefail
cd "$(dirname "$0")/.."

scripts/get-fonts.sh || echo "Could not download Boska and Switzer. Vox will use Geist instead." >&2
swift build -c release --product VoxApp
swift build -c release --product vox
bin="$(swift build -c release --show-bin-path)"
app="build/Vox.app"

rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Helpers" "$app/Contents/Resources"
cp "$bin/VoxApp" "$app/Contents/MacOS/Vox"
# Not in MacOS: on most disks "vox" and "Vox" are the same file name.
cp "$bin/vox" "$app/Contents/Helpers/vox"
for bundle in "$bin"/*.bundle; do
  [ -e "$bundle" ] && cp -R "$bundle" "$app/Contents/Resources/"
done
cp -R Resources/AppIcon.icns Resources/Fonts Resources/Languages "$app/Contents/Resources/"
cat > "$app/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleIdentifier</key><string>io.github.wkkny.vox</string>
  <key>CFBundleName</key><string>Vox</string>
  <key>CFBundleExecutable</key><string>Vox</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>0.1</string>
  <key>CFBundleVersion</key><string>1</string>
  <key>LSMinimumSystemVersion</key><string>14.0</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>NSMicrophoneUsageDescription</key><string>Vox listens only while you hold the shortcut, and sends that audio to Sarvam to turn it into text.</string>
</dict></plist>
PLIST

identity="$(security find-identity -v -p codesigning | awk '/Apple Development/ {print $2; exit}')"
codesign --force --sign "${identity:--}" --identifier io.github.wkkny.vox.cli "$app/Contents/Helpers/vox"
codesign --force --sign "${identity:--}" "$app"
codesign --verify --strict "$app"
echo "Built $app (signed: ${identity:-ad hoc})"

if [ "${1:-}" = "--install" ]; then
  # Another app may use this name. Only ever replace our own.
  if [ -e /Applications/Vox.app ] &&
     [ "$(defaults read /Applications/Vox.app/Contents/Info CFBundleIdentifier 2>/dev/null)" != "io.github.wkkny.vox" ]; then
    echo "/Applications/Vox.app is a different app. Not replacing it." >&2
    exit 1
  fi
  pkill -f '^/Applications/Vox.app/Contents/MacOS/Vox' 2>/dev/null && sleep 0.5 || true
  rm -rf /Applications/Vox.app
  cp -R "$app" /Applications/
  open /Applications/Vox.app
  echo "Installed and opened /Applications/Vox.app"
fi
