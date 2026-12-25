#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
# Icons travel as base64 text so they can be pushed through the GitHub connector.
for b in icons/*.png.b64; do
  [ -e "$b" ] || continue
  out="${b%.b64}"
  [ -f "$out" ] || base64 -D -i "$b" -o "$out" 2>/dev/null || base64 -d "$b" > "$out"
done
SDK=$(xcrun --sdk iphoneos --show-sdk-path)
rm -rf Payload Muse-v140.ipa
mkdir -p Payload/Muse.app
cp Info.plist Payload/Muse.app/
cp icons/*.png Payload/Muse.app/
ibtool --compile Payload/Muse.app/LaunchScreen.storyboardc LaunchScreen.storyboard
xcrun --sdk iphoneos swiftc -O -whole-module-optimization \
  -target arm64-apple-ios14.0 -sdk "$SDK" \
  -framework UIKit -framework WebKit -framework Foundation \
  main.swift -o Payload/Muse.app/Muse
chmod +x Payload/Muse.app/Muse
printf 'APPL????' > Payload/Muse.app/PkgInfo
codesign --force --sign - --timestamp=none --entitlements Entitlements.plist Payload/Muse.app
zip -qry Muse-v140.ipa Payload
ls -lh Muse-v140.ipa
file Payload/Muse.app/Muse
/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' Payload/Muse.app/Info.plist
/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' Payload/Muse.app/Info.plist
/usr/libexec/PlistBuddy -c 'Print :CFBundleVersion' Payload/Muse.app/Info.plist
/usr/libexec/PlistBuddy -c 'Print :MinimumOSVersion' Payload/Muse.app/Info.plist
unzip -l Muse-v140.ipa
