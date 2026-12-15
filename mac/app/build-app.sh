#!/bin/sh
# Builds Alice.app from mac/app/*.swift with the command-line Swift toolchain (no Xcode project).
# The bundle is ad-hoc signed, like the other Mac programs in mac/pack.sh.
# Usage: sh mac/app/build-app.sh OUTDIR [--fixtures]     -> OUTDIR/Alice.app
set -eu
cd "$(dirname "$0")/../.."; REPO=$(pwd)
OUT=$1; mkdir -p "$OUT"
case "${2:-}" in
  '') set -- ;;
  --fixtures) set -- -D FIXTURE_READER ;;
  *) echo "Unknown build option: $2" >&2; exit 2 ;;
esac
APP="$OUT/Alice.app"
rm -rf "$APP"; mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"

cat > "$APP/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleName</key><string>Alice</string>
  <key>CFBundleDisplayName</key><string>AL-OS</string>
  <key>CFBundleIdentifier</key><string>com.grayrobert.al-os</string>
  <key>CFBundleVersion</key><string>0.10.0</string>
  <key>CFBundleShortVersionString</key><string>0.10.0</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleExecutable</key><string>Alice</string>
  <key>LSMinimumSystemVersion</key><string>13.0</string>
  <key>NSPrincipalClass</key><string>NSApplication</string>
</dict>
</plist>
PLIST

cp mac/content-rules.json "$APP/Contents/Resources/content-rules.json"

echo "compiling AliceUI..."
swiftc "$@" -O -target arm64-apple-macosx13.0 \
  -o "$APP/Contents/MacOS/Alice" \
  mac/app/main.swift mac/app/AppDelegate.swift mac/app/ChatView.swift \
  mac/app/ReaderView.swift mac/app/EngineBridge.swift mac/app/Reader.swift \
  -framework Cocoa -framework WebKit

codesign --force --sign - "$APP"
echo "built $APP"
