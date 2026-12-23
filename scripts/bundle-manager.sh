#!/usr/bin/env bash
set -euo pipefail
bin="${1:?SwiftPM binary directory}"
app="${2:?Destination .app path}"
version="${3:?Version}"
[[ ! -e "$app" && "$app" == *.app && "$version" =~ ^[0-9]+[.][0-9]+[.][0-9]+$ ]]

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
BUNDLE_ID="${BUNDLE_ID:-io.github.fangshuor.spotpinyin}"
SIGN_ID="${CODESIGN_IDENTITY:--}"
INCLUDE_LAUNCHER="${INCLUDE_LAUNCHER:-1}"

mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
swift "$ROOT_DIR/scripts/manager-icon.swift" "$app/Contents/Resources/Manager.icns"
if [[ -f "$ROOT_DIR/Resources/PrivacyInfo.xcprivacy" ]]; then
  cp "$ROOT_DIR/Resources/PrivacyInfo.xcprivacy" "$app/Contents/Resources/PrivacyInfo.xcprivacy"
fi

cat > "$app/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleDevelopmentRegion</key><string>zh_CN</string>
  <key>CFBundleLocalizations</key>
  <array>
    <string>zh-Hans</string>
    <string>en</string>
  </array>
  <key>CFBundleIconFile</key><string>Manager.icns</string>
  <key>CFBundleIdentifier</key><string>$BUNDLE_ID</string>
  <key>CFBundleName</key><string>SpotPinyin</string>
  <key>CFBundleDisplayName</key><string>SpotPinyin</string>
  <key>CFBundleExecutable</key><string>SpotPinyinManager</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>$version</string>
  <key>CFBundleVersion</key><string>$version</string>
  <key>LSApplicationCategoryType</key><string>public.app-category.utilities</string>
  <key>LSMinimumSystemVersion</key><string>13.0</string>
  <key>NSHighResolutionCapable</key><true/>
  <key>NSPrincipalClass</key><string>NSApplication</string>
  <key>NSHumanReadableCopyright</key><string>Copyright © 2026 Enze Liu. Released under the MIT License.</string>
</dict></plist>
PLIST

INNER_SIGN_FLAGS=(--force --sign "$SIGN_ID")
OUTER_SIGN_FLAGS=(--force --sign "$SIGN_ID")
if [[ "$SIGN_ID" != "-" ]]; then
  INNER_SIGN_FLAGS+=(--options runtime --timestamp)
  OUTER_SIGN_FLAGS+=(--options runtime --timestamp)
fi
if [[ -n "${ENTITLEMENTS_PATH:-}" ]]; then
  OUTER_SIGN_FLAGS+=(--entitlements "$ENTITLEMENTS_PATH")
fi

cp "$bin/SpotPinyinManager" "$app/Contents/MacOS/"
codesign "${INNER_SIGN_FLAGS[@]}" "$app/Contents/MacOS/SpotPinyinManager"

if [[ "$INCLUDE_LAUNCHER" == "1" ]]; then
  cp "$bin/SpotPinyinLauncher" "$app/Contents/MacOS/"
  codesign "${INNER_SIGN_FLAGS[@]}" "$app/Contents/MacOS/SpotPinyinLauncher"
fi

codesign "${OUTER_SIGN_FLAGS[@]}" "$app"
codesign --verify --deep --strict "$app"
