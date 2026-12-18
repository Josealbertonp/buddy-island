#!/bin/zsh
# Builds "Claude Island.app" from the Swift package (works with Command Line Tools only — no Xcode needed).
# Usage: Scripts/build_app.sh [debug|release]   → build/Claude Island.app
set -euo pipefail
cd "${0:A:h}/.."
CONFIG="${1:-release}"
APP="build/Claude Island.app"
# Version: $VERSION env (CI passes the tag) → latest git tag → 0.1.0
# `|| true`: shallow CI checkouts have no tags, and with pipefail a failing `git describe` would abort the script.
VERSION="${VERSION:-$( (git describe --tags --abbrev=0 2>/dev/null || true) | sed 's/^v//')}"
VERSION="${VERSION:-0.1.0}"
BUILD_NUMBER="$(git rev-list --count HEAD 2>/dev/null || true)"
BUILD_NUMBER="${BUILD_NUMBER:-1}"

swift build -c "$CONFIG"
BIN="$(swift build -c "$CONFIG" --show-bin-path)/ClaudeIsland"

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/ClaudeIsland"

# Optional authorized Clawd artwork (PNG frames per state) — overrides the built-in pixel art.
if find Resources/Clawd -name '*.png' | grep -q .; then cp -R Resources/Clawd "$APP/Contents/Resources/"; fi

# App icon: Resources/AppIcon.png (1024×1024) if present, otherwise the rendered fallback.
ICON_SRC="Resources/AppIcon.png"
TMP="$(mktemp -d)"
if [[ ! -f "$ICON_SRC" ]]; then
  "$BIN" --render-icon "$TMP/icon.png"
  ICON_SRC="$TMP/icon.png"
fi
ICONSET="$TMP/AppIcon.iconset"
mkdir -p "$ICONSET"
for s in 16 32 128 256 512; do
  sips -s format png -z $s $s "$ICON_SRC" --out "$ICONSET/icon_${s}x${s}.png" >/dev/null
  sips -s format png -z $((s*2)) $((s*2)) "$ICON_SRC" --out "$ICONSET/icon_${s}x${s}@2x.png" >/dev/null
done
iconutil -c icns "$ICONSET" -o "$APP/Contents/Resources/AppIcon.icns"
rm -rf "$TMP"

cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleName</key><string>Claude Island</string>
  <key>CFBundleDisplayName</key><string>Claude Island</string>
  <key>CFBundleIdentifier</key><string>dev.claudeisland.app</string>
  <key>CFBundleExecutable</key><string>ClaudeIsland</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>${VERSION}</string>
  <key>CFBundleVersion</key><string>${BUILD_NUMBER}</string>
  <key>LSMinimumSystemVersion</key><string>14.0</string>
  <key>LSUIElement</key><true/>
  <key>NSHighResolutionCapable</key><true/>
  <key>NSPrincipalClass</key><string>NSApplication</string>
  <key>LSApplicationCategoryType</key><string>public.app-category.developer-tools</string>
  <key>NSAppleEventsUsageDescription</key><string>Claude Island seleciona a aba do Terminal ou do iTerm onde sua sessão do Claude Code está rodando.</string>
</dict>
</plist>
PLIST

# Ad-hoc signature (local use). Replace "-" with a Developer ID identity for distribution.
codesign --force --deep --sign - --options runtime --entitlements Resources/ClaudeIsland.entitlements "$APP"
codesign --verify --deep --strict "$APP"
echo "✔ Built $APP ($CONFIG, $VERSION build $BUILD_NUMBER)"
