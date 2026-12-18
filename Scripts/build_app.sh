#!/bin/zsh
# Builds "Buddy Island.app" from the Swift package (works with Command Line Tools only — no Xcode needed).
# Usage: Scripts/build_app.sh [debug|release]   → build/Buddy Island.app
set -euo pipefail
cd "${0:A:h}/.."
CONFIG="${1:-release}"
APP="build/Buddy Island.app"
# Version: $VERSION env (CI passes the tag) → latest git tag → 0.1.0
# `|| true`: shallow CI checkouts have no tags, and with pipefail a failing `git describe` would abort the script.
VERSION="${VERSION:-$( (git describe --tags --abbrev=0 2>/dev/null || true) | sed 's/^v//')}"
VERSION="${VERSION:-0.1.0}"
BUILD_NUMBER="$(git rev-list --count HEAD 2>/dev/null || true)"
BUILD_NUMBER="${BUILD_NUMBER:-1}"

swift build -c "$CONFIG"
BIN="$(swift build -c "$CONFIG" --show-bin-path)/BuddyIsland"

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/BuddyIsland"

# Declare the supported languages (strings live in code; see Core/Localization). The empty .lproj
# folders let macOS pick the app language and offer it under System Settings → Language & Region.
for lang in en pt-BR; do
  mkdir -p "$APP/Contents/Resources/$lang.lproj"
  echo '/* Buddy Island */' > "$APP/Contents/Resources/$lang.lproj/InfoPlist.strings"
done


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
  <key>CFBundleName</key><string>Buddy Island</string>
  <key>CFBundleDisplayName</key><string>Buddy Island</string>
  <key>CFBundleIdentifier</key><string>dev.buddyisland.app</string>
  <key>CFBundleExecutable</key><string>BuddyIsland</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>CFBundleDevelopmentRegion</key><string>en</string>
  <key>CFBundleLocalizations</key><array><string>en</string><string>pt-BR</string></array>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>${VERSION}</string>
  <key>CFBundleVersion</key><string>${BUILD_NUMBER}</string>
  <key>LSMinimumSystemVersion</key><string>14.0</string>
  <key>LSUIElement</key><true/>
  <key>NSHighResolutionCapable</key><true/>
  <key>NSPrincipalClass</key><string>NSApplication</string>
  <key>LSApplicationCategoryType</key><string>public.app-category.developer-tools</string>
  <key>NSAppleEventsUsageDescription</key><string>Buddy Island selects the Terminal or iTerm tab where your Claude Code session is running.</string>
</dict>
</plist>
PLIST

# Ad-hoc signature (local use). Replace "-" with a Developer ID identity for distribution.
# Signing: ad-hoc by default (local use). Set SIGN_IDENTITY="Developer ID Application: Name (TEAMID)"
# to produce a build that can be notarized (hardened runtime + secure timestamp).
# Local builds use the stable "Buddy Island Local" identity when it exists
# (see Scripts/setup_local_signing.sh) so macOS keeps Accessibility/Automation permissions.
if [[ -z "${SIGN_IDENTITY:-}" ]] && security find-certificate -c "Buddy Island Local" "$HOME/Library/Keychains/login.keychain-db" >/dev/null 2>&1; then
  SIGN_IDENTITY="Buddy Island Local"
fi
# Identity created before the rename.
if [[ -z "${SIGN_IDENTITY:-}" ]] && security find-certificate -c "Claude Island Local" "$HOME/Library/Keychains/login.keychain-db" >/dev/null 2>&1; then
  SIGN_IDENTITY="Claude Island Local"
fi
SIGN_IDENTITY="${SIGN_IDENTITY:--}"
if [[ "$SIGN_IDENTITY" == "-" || "$SIGN_IDENTITY" == *"Island Local" ]]; then
  # Ad-hoc or local identity: no secure timestamp (requires an Apple-issued certificate).
  codesign --force --deep --sign "$SIGN_IDENTITY" --options runtime --entitlements Resources/BuddyIsland.entitlements "$APP"
else
  codesign --force --deep --sign "$SIGN_IDENTITY" --options runtime --timestamp \
    --entitlements Resources/BuddyIsland.entitlements "$APP"
fi
codesign --verify --deep --strict "$APP"
echo "✔ Built $APP ($CONFIG, $VERSION build $BUILD_NUMBER)"
