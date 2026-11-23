#!/bin/bash
set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd)"
bundle="$root/dist/ROSurvivorsVisual.app"
mkdir -p "$bundle/Contents/MacOS" "$bundle/Contents/Resources"
mkdir -p "$root/dist/module-cache"
CLANG_MODULE_CACHE_PATH="$root/dist/module-cache" swiftc -module-cache-path "$root/dist/module-cache" -O -framework AppKit -framework WebKit -framework Vision -framework ScreenCaptureKit "$root/macos/VisualClassifier.swift" "$root/macos/VisualBattle.swift" "$root/macos/ROSurvivorsApp.swift" -o "$bundle/Contents/MacOS/ROSurvivors"
cat > "$bundle/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>com.justinjiang.rosurvivors.visual</string>
<key>CFBundleName</key><string>ROSurvivorsVisual</string>
<key>CFBundleDisplayName</key><string>RO Survivors 视觉助手</string>
<key>CFBundleExecutable</key><string>ROSurvivors</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleVersion</key><string>1</string>
<key>CFBundleShortVersionString</key><string>0.2.0</string>
<key>NSPrincipalClass</key><string>NSApplication</string>
<key>NSHighResolutionCapable</key><true/>
</dict></plist>
PLIST
{ git -C "$root" rev-parse HEAD; shasum -a 256 "$root"/macos/*.swift "$root"/macos/*.js "$root"/scripts/*.sh; } > "$bundle/Contents/Resources/build-version.txt"
cp "$root/macos/WindowAudio.js" "$bundle/Contents/Resources/WindowAudio.js"
codesign --force --deep --sign - "$bundle"
echo "$bundle"
