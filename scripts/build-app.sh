#!/usr/bin/env bash
# Builds build/iTonos.app (universal: Apple Silicon + Intel) and a zip of it.
#
#   scripts/build-app.sh                  # ad-hoc signed
#   SIGN_IDENTITY="Developer ID Application: …" scripts/build-app.sh
set -euo pipefail
cd "$(dirname "$0")/.."

VERSION="${VERSION:-0.1.0}"
ARCHS=(--arch arm64 --arch x86_64)
[[ "${UNIVERSAL:-1}" == "0" ]] && ARCHS=()

swift build -c release "${ARCHS[@]}" --product iTonos
BIN="$(swift build -c release "${ARCHS[@]}" --show-bin-path)"

APP=build/iTonos.app
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN/iTonos" "$APP/Contents/MacOS/iTonos"
cp Sources/ITonosCore/Resources/el.itonos "$APP/Contents/Resources/el.itonos"
[[ -f Resources/AppIcon.icns ]] && cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"

cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleName</key><string>iTonos</string>
    <key>CFBundleDisplayName</key><string>iTonos</string>
    <key>CFBundleIdentifier</key><string>io.github.itonos.iTonos</string>
    <key>CFBundleExecutable</key><string>iTonos</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>CFBundleShortVersionString</key><string>${VERSION}</string>
    <key>CFBundleVersion</key><string>${VERSION}</string>
    <key>CFBundleIconFile</key><string>AppIcon</string>
    <key>CFBundleDevelopmentRegion</key><string>el</string>
    <key>LSMinimumSystemVersion</key><string>13.0</string>
    <key>LSUIElement</key><true/>
    <key>NSHumanReadableCopyright</key><string>Open source (MIT). Dictionary: LibreOffice el_GR.</string>
</dict>
</plist>
PLIST

codesign --force --sign "${SIGN_IDENTITY:--}" --timestamp=none "$APP"
codesign --verify --verbose "$APP"

rm -f "build/iTonos-${VERSION}.zip"
(cd build && ditto -c -k --keepParent iTonos.app "iTonos-${VERSION}.zip")
echo "Built $APP and build/iTonos-${VERSION}.zip"
