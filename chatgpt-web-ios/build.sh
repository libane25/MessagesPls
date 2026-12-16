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
rm -rf Payload ChatGPT-v102.ipa
mkdir -p Payload/ChatGPT.app
cp Info.plist Payload/ChatGPT.app/
cp icons/*.png Payload/ChatGPT.app/
ibtool --compile Payload/ChatGPT.app/LaunchScreen.storyboardc LaunchScreen.storyboard
xcrun --sdk iphoneos swiftc -O -whole-module-optimization \
  -target arm64-apple-ios14.0 -sdk "$SDK" \
  -framework UIKit -framework WebKit -framework Foundation \
  main.swift -o Payload/ChatGPT.app/ChatGPT
chmod +x Payload/ChatGPT.app/ChatGPT
printf 'APPL????' > Payload/ChatGPT.app/PkgInfo
codesign --force --sign - --timestamp=none --entitlements Entitlements.plist Payload/ChatGPT.app
zip -qry ChatGPT-v102.ipa Payload
ls -lh ChatGPT-v102.ipa
file Payload/ChatGPT.app/ChatGPT
/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' Payload/ChatGPT.app/Info.plist
/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' Payload/ChatGPT.app/Info.plist
/usr/libexec/PlistBuddy -c 'Print :CFBundleVersion' Payload/ChatGPT.app/Info.plist
/usr/libexec/PlistBuddy -c 'Print :MinimumOSVersion' Payload/ChatGPT.app/Info.plist
unzip -l ChatGPT-v102.ipa
