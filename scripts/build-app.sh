#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."

echo "==> swift build -c release"
swift build -c release

APP_NAME="ClipPawPaw"
BUILD_DIR=".build/release"
BUNDLE="dist/${APP_NAME}.app"
BIN="${BUILD_DIR}/${APP_NAME}"

rm -rf "$BUNDLE"
mkdir -p "${BUNDLE}/Contents/MacOS" "${BUNDLE}/Contents/Resources"

cp "$BIN" "${BUNDLE}/Contents/MacOS/${APP_NAME}"

# SwiftPM 生成的本地化资源包（zh-Hans / zh-Hant / en 的 Localizable.strings）
RES_BUNDLE="${BUILD_DIR}/${APP_NAME}_${APP_NAME}.bundle"
if [ -d "$RES_BUNDLE" ]; then
    cp -R "$RES_BUNDLE" "${BUNDLE}/Contents/Resources/"
fi

# 界面图标资源、应用图标
if [ -d "Resources/ClipPawPawUI.bundle" ]; then
    cp -R "Resources/ClipPawPawUI.bundle" "${BUNDLE}/Contents/Resources/"
fi
if [ -f "Resources/AppIcon.icns" ]; then
    cp "Resources/AppIcon.icns" "${BUNDLE}/Contents/Resources/"
fi
if [ -f "Resources/app-icon.png" ]; then
    cp "Resources/app-icon.png" "${BUNDLE}/Contents/Resources/"
fi

cat > "${BUNDLE}/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key><string>zh-Hans</string>
    <key>CFBundleLocalizations</key>
    <array>
        <string>zh-Hans</string>
        <string>zh-Hant</string>
        <string>en</string>
    </array>
    <key>CFBundleExecutable</key><string>ClipPawPaw</string>
    <key>CFBundleIdentifier</key><string>co.yujie.app.clip-paw-paw</string>
    <key>CFBundleInfoDictionaryVersion</key><string>6.0</string>
    <key>CFBundleIconFile</key><string>AppIcon</string>
    <key>CFBundleIconName</key><string>AppIcon</string>
    <key>CFBundleName</key><string>ClipPawPaw</string>
    <key>CFBundleDisplayName</key><string>爪迹</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>CFBundleShortVersionString</key><string>1.0.0</string>
    <key>CFBundleVersion</key><string>1</string>
    <key>LSApplicationCategoryType</key><string>public.app-category.productivity</string>
    <key>LSMinimumSystemVersion</key><string>26.0</string>
    <key>LSUIElement</key><true/>
    <key>NSHighResolutionCapable</key><true/>
    <key>NSDesktopFolderUsageDescription</key><string>爪迹 reads image files you copy to keep them in your clipboard history.</string>
    <key>NSDocumentsFolderUsageDescription</key><string>爪迹 reads image files you copy to keep them in your clipboard history.</string>
    <key>NSDownloadsFolderUsageDescription</key><string>爪迹 reads image files you copy to keep them in your clipboard history.</string>
    <key>NSHumanReadableCopyright</key><string>© 2026 yujie. All rights reserved.</string>
</dict>
</plist>
PLIST

echo "==> ad-hoc codesign"
codesign --force --deep --sign - --options runtime "$BUNDLE"
codesign -dv "$BUNDLE" 2>&1 | head -5

echo "==> build DMG"
mkdir -p dist
rm -f "dist/${APP_NAME}.dmg"
STAGE="$(mktemp -d)"
cp -R "$BUNDLE" "$STAGE/"
ln -s /Applications "$STAGE/Applications"
hdiutil create -volname "爪迹" -srcfolder "$STAGE" -ov -format UDZO "dist/${APP_NAME}.dmg" >/dev/null
rm -rf "$STAGE"

echo "Done:"
ls -lh "dist/${APP_NAME}.dmg"
echo "Run: open '${BUNDLE}'"
