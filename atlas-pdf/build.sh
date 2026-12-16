#!/bin/bash
# Build Atlas PDF for Intel Macs, macOS Catalina (10.15) and later.
set -euo pipefail
cd "$(dirname "$0")"
find icons -name '*.png.b64' | while read -r b; do
  out="${b%.b64}"
  [ -f "$out" ] || base64 -D -i "$b" -o "$out" 2>/dev/null || base64 -d "$b" > "$out"
done
rm -rf "Atlas PDF.app" AtlasPDF-v100.zip AtlasPDF-v100.dmg dmg-stage
mkdir -p "Atlas PDF.app/Contents/MacOS" "Atlas PDF.app/Contents/Resources"
cp Info.plist "Atlas PDF.app/Contents/Info.plist"
printf 'APPL????' > "Atlas PDF.app/Contents/PkgInfo"
# Icon: build .icns from the iconset PNGs when iconutil is available.
if [ -d icons/AppIcon.iconset ]; then
  iconutil -c icns icons/AppIcon.iconset -o "Atlas PDF.app/Contents/Resources/AppIcon.icns" || true
fi
SDK=$(xcrun --sdk macosx --show-sdk-path)
echo "::notice::Compiling Atlas PDF (x86_64, macOS 10.15)"
if ! xcrun --sdk macosx swiftc -O -whole-module-optimization \
  -target x86_64-apple-macosx10.15 -sdk "$SDK" \
  -framework AppKit -framework PDFKit -framework Vision -framework Quartz \
  main.swift -o "Atlas PDF.app/Contents/MacOS/AtlasPDF" > compile.log 2>&1; then
  cat compile.log
  grep -E 'error:' compile.log | head -12 | while IFS= read -r line; do echo "::error::$line"; done
  exit 1
fi
cat compile.log
chmod +x "Atlas PDF.app/Contents/MacOS/AtlasPDF"
codesign --force --sign - --timestamp=none "Atlas PDF.app"
codesign --verify --verbose=2 "Atlas PDF.app" || true
cp README.txt "Atlas PDF.app/Contents/Resources/README.txt" || true
# Zip for chat delivery + DMG for drag-to-Applications install.
ditto -c -k --keepParent "Atlas PDF.app" AtlasPDF-v100.zip
mkdir -p dmg-stage
cp -R "Atlas PDF.app" dmg-stage/
cp README.txt dmg-stage/ || true
ln -s /Applications dmg-stage/Applications
hdiutil create -volname "Atlas PDF" -srcfolder dmg-stage -ov -format UDZO AtlasPDF-v100.dmg
rm -rf dmg-stage
ls -lh AtlasPDF-v100.zip AtlasPDF-v100.dmg
file "Atlas PDF.app/Contents/MacOS/AtlasPDF"
lipo -info "Atlas PDF.app/Contents/MacOS/AtlasPDF" || true
otool -l "Atlas PDF.app/Contents/MacOS/AtlasPDF" | grep -A3 -E 'LC_VERSION_MIN_MACOSX|LC_BUILD_VERSION' | head -20 || true
/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "Atlas PDF.app/Contents/Info.plist"
/usr/libexec/PlistBuddy -c 'Print :LSMinimumSystemVersion' "Atlas PDF.app/Contents/Info.plist"
unzip -l AtlasPDF-v100.zip
du -sh "Atlas PDF.app"
