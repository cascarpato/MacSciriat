#!/bin/zsh
# Compila MacSciriat e crea il bundle MacSciriat.app nella cartella build/.
set -euo pipefail
cd "$(dirname "$0")"

APP="build/MacSciriat.app"
ARCHS=(--arch arm64 --arch x86_64)   # app universale: Apple Silicon e Intel
swift build -c release "${ARCHS[@]}"

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$(swift build -c release "${ARCHS[@]}" --show-bin-path)/MacSciriat" "$APP/Contents/MacOS/MacSciriat"
cp Assets/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
cp -R Resources/*.lproj "$APP/Contents/Resources/"   # localizzazioni (it, en)

cat > "$APP/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleName</key><string>MacSciriat</string>
    <key>CFBundleDisplayName</key><string>MacSciriat</string>
    <key>CFBundleIdentifier</key><string>it.integra-sc.MacSciriat</string>
    <key>CFBundleExecutable</key><string>MacSciriat</string>
    <key>CFBundleIconFile</key><string>AppIcon</string>
    <key>CFBundleDevelopmentRegion</key><string>it</string>
    <key>CFBundleLocalizations</key>
    <array><string>it</string><string>en</string></array>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>CFBundleShortVersionString</key><string>1.1</string>
    <key>CFBundleVersion</key><string>2</string>
    <key>LSMinimumSystemVersion</key><string>14.0</string>
    <key>LSApplicationCategoryType</key><string>public.app-category.utilities</string>
    <key>NSHighResolutionCapable</key><true/>
    <key>NSAppleEventsUsageDescription</key>
    <string>MacSciriat usa il Finder per svuotare il Cestino.</string>
</dict>
</plist>
PLIST

codesign --force --deep --sign - "$APP"
echo "✅ Creato $APP"
