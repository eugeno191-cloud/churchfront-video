#!/bin/zsh
# Builds "Cue Live.app" (release) next to this script.
# ./build.sh share builds for Intel and Apple silicon Macs and zips it for other people to download.
# MACOS12=1 ./build.sh share makes one that also opens on macOS 12 and 13.
# The executable inside and the MCP binary keep their CueVideo names on purpose.
set -e
cd "$(dirname "$0")"
MODE=${1:-release}
ARCHS=()
if [ "$MODE" = share ]; then SHARE=1; MODE=release; ARCHS=(--arch arm64 --arch x86_64); fi
OLDEST=14.0
if [ "$MACOS12" = 1 ]; then
  export MACOS12
  OLDEST=12.0
  # Churchfront's design kit asks for macOS 14, though one line of it is all that needs more than
  # 12, and Cue Live doesn't use that line. This lowers a scratch copy, never the kit itself.
  KIT=Packages/churchfront-kit
  if [ ! -d "$KIT" ]; then MACOS12=0 swift package resolve; MACOS12=0 swift package edit churchfront-kit; fi
  sed -i '' 's/\.macOS(\.v14)/.macOS(.v12)/' "$KIT/Package.swift"
  sed -i '' 's/\.tracking(1\.4)//' "$KIT/Sources/CueDesign/SignalFont.swift"
  # Put back the normal kit afterwards, so a plain build works again.
  trap 'MACOS12=0 swift package unedit --force churchfront-kit' EXIT
fi
swift build -c $MODE $ARCHS
BIN="$(swift build -c $MODE $ARCHS --show-bin-path)/CueVideo"
APP="Cue Live.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/CueVideo"
cp "$(dirname "$BIN")/cuevideo-mcp" "$APP/Contents/MacOS/cuevideo-mcp"
cp Resources/Figtree-VariableFont_wght.ttf Resources/OFL.txt LICENSE NOTICE "$APP/Contents/Resources/"
cp Resources/Wordmark.png "$APP/Contents/Resources/"
[ -f Resources/AppIcon.icns ] && cp Resources/AppIcon.icns "$APP/Contents/Resources/"
cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleName</key><string>Cue Live</string>
  <key>CFBundleDisplayName</key><string>Cue Live</string>
  <key>CFBundleIdentifier</key><string>org.localchurch.cuelive</string>
  <key>CFBundleExecutable</key><string>CueVideo</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>1.3.0</string>
  <key>CFBundleVersion</key><string>12</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>LSMinimumSystemVersion</key><string>$OLDEST</string>
  <key>NSHumanReadableCopyright</key><string>A modified version of Churchfront Video, Copyright 2026 Churchfront LLC, under the Apache License 2.0. Not affiliated with or endorsed by Churchfront LLC.</string>
  <key>NSHighResolutionCapable</key><true/>
  <key>NSPrincipalClass</key><string>NSApplication</string>
  <key>NSLocalNetworkUsageDescription</key><string>Cue Live controls your ATEM switcher and PTZ cameras and shows NDI video from your network.</string>
  <key>NSAppTransportSecurity</key><dict><key>NSAllowsLocalNetworking</key><true/></dict>
  <key>NSBonjourServices</key><array><string>_ndi._tcp</string><string>_blackmagic._tcp</string><string>_http._tcp</string></array>
</dict>
</plist>
PLIST
# Copies shared with other people say plainly that they aren't Churchfront's own release.
[ -n "$SHARE" ] && cat > "$APP/Contents/Resources/MODIFIED.txt" <<'NOTE'
Cue Live is a modified version of Churchfront Video, shared by a church under the Apache License
2.0 (LICENSE). It is not affiliated with, supported by or endorsed by Churchfront LLC.
Original: https://github.com/Churchfront/churchfront-video
Changes:  https://github.com/eugeno191-cloud/churchfront-video/tree/cue-live
NOTE
codesign --force --deep --sign - "$APP"
# Tell Finder and the Dock the bundle changed, so they drop the icon they remembered.
touch "$APP"
/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -f "$APP" 2>/dev/null || true
echo "Built $(pwd)/$APP"
if [ -n "$SHARE" ]; then
  mkdir -p dist
  ZIP=dist/Cue-Live-mac.zip
  [ "$MACOS12" = 1 ] && ZIP=dist/Cue-Live-mac-macOS12.zip
  ditto -c -k --keepParent "$APP" $ZIP
  echo "Zipped $(pwd)/$ZIP"
fi
