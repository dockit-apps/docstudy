#!/bin/zsh
# Builds DocStudy.app into ./build. Usage: scripts/build-app.sh [debug|release] [--open|--install]
#   --install  copies the app to /Applications and launches it from there
# Environment (used by CI):
#   DOCSTUDY_VERSION  CFBundleShortVersionString (default 0.1.0)
#   DOCSTUDY_BUILD    CFBundleVersion (default 1)
#   DOCSTUDY_ARCHS    e.g. "arm64 x86_64" for a universal binary (needs full Xcode; default: this Mac's arch)
set -euo pipefail

cd "$(dirname "$0")/.."
CONFIG="${1:-release}"
APP="build/DocStudy.app"
VERSION="${DOCSTUDY_VERSION:-0.1.0}"
BUILD_NUMBER="${DOCSTUDY_BUILD:-1}"

ARCH_ARGS=()
for arch in ${=DOCSTUDY_ARCHS:-}; do ARCH_ARGS+=(--arch "$arch"); done

swift build -c "$CONFIG" "${ARCH_ARGS[@]}"
BIN="$(swift build -c "$CONFIG" "${ARCH_ARGS[@]}" --show-bin-path)/DocStudy"

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/DocStudy"
# MCP server for Claude Desktop, next to the app binary (see scripts/install-mcp.sh).
cp "$(dirname "$BIN")/docstudy-mcp" "$APP/Contents/MacOS/docstudy-mcp"
[[ -f Resources/AppIcon.icns ]] && cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"

cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleName</key><string>DocStudy</string>
    <key>CFBundleDisplayName</key><string>DocStudy</string>
    <key>CFBundleIdentifier</key><string>local.docstudy</string>
    <key>CFBundleExecutable</key><string>DocStudy</string>
    <key>CFBundleIconFile</key><string>AppIcon</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>CFBundleShortVersionString</key><string>$VERSION</string>
    <key>CFBundleVersion</key><string>$BUILD_NUMBER</string>
    <key>LSMinimumSystemVersion</key><string>26.0</string>
    <key>LSApplicationCategoryType</key><string>public.app-category.education</string>
    <key>NSHighResolutionCapable</key><true/>
    <key>NSPrincipalClass</key><string>NSApplication</string>
    <key>NSCalendarsFullAccessUsageDescription</key><string>DocStudy shows your events and creates new ones for your modules.</string>
    <key>NSCalendarsWriteOnlyAccessUsageDescription</key><string>DocStudy creates events for your modules.</string>
    <key>NSRemindersFullAccessUsageDescription</key><string>DocStudy keeps one reminder list per module.</string>
    <key>NSRemindersUsageDescription</key><string>DocStudy keeps one reminder list per module.</string>
    <key>NSCalendarsUsageDescription</key><string>DocStudy shows your events and creates new ones for your modules.</string>
</dict>
</plist>
PLIST

# Ad-hoc signature so macOS runs it locally without Gatekeeper prompts.
codesign --force --deep --sign - "$APP" >/dev/null
echo "Built $APP ($VERSION, $(lipo -archs "$APP/Contents/MacOS/DocStudy"))"

if [[ "${2:-}" == "--install" ]]; then
    pkill -x DocStudy 2>/dev/null || true
    rm -rf /Applications/DocStudy.app
    cp -R "$APP" /Applications/DocStudy.app
    echo "Installed /Applications/DocStudy.app"
    open /Applications/DocStudy.app
elif [[ "${2:-}" == "--open" ]]; then
    open "$APP"
fi
exit 0
