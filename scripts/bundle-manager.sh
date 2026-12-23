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

ICON_TMP="$(mktemp -d)"
trap 'rm -rf "$ICON_TMP"' EXIT
XCASSETS_DIR="$ICON_TMP/Assets.xcassets"

swift "$ROOT_DIR/scripts/manager-icon.swift" "$app/Contents/Resources/AppIcon.icns" "" "$XCASSETS_DIR"

if xcrun --find actool >/dev/null 2>&1; then
  xcrun actool "$XCASSETS_DIR" \
    --compile "$app/Contents/Resources" \
    --platform macosx \
    --minimum-deployment-target 13.0 \
    --app-icon AppIcon \
    --output-partial-info-plist "$ICON_TMP/assetcatalog_info.plist" >/dev/null
fi

if [[ -f "$ROOT_DIR/Resources/PrivacyInfo.xcprivacy" ]]; then
  cp "$ROOT_DIR/Resources/PrivacyInfo.xcprivacy" "$app/Contents/Resources/PrivacyInfo.xcprivacy"
fi

SDK_VER="$(xcrun --sdk macosx --show-sdk-version 2>/dev/null || echo "14.0")"
SDK_BUILD="$(xcrun --sdk macosx --show-sdk-build-version 2>/dev/null || echo "23A344")"
# DTXcodeBuild must be the installed Xcode's own build (version.plist). Xcode's Info.plist
# DTXcodeBuild names the internal build that compiled Xcode; App Store Connect rejects it (90301).
XCODE_CONTENTS="$(dirname "$(xcode-select -p 2>/dev/null || echo /Applications/Xcode.app/Contents/Developer)")"
DT_XCODE="$(plutil -extract DTXcode raw "$XCODE_CONTENTS/Info.plist" 2>/dev/null || echo "1500")"
DT_XCODE_BUILD="$(plutil -extract ProductBuildVersion raw "$XCODE_CONTENTS/version.plist" 2>/dev/null || echo "15A240d")"
OS_BUILD="$(sw_vers -buildVersion 2>/dev/null || echo "23A344")"

cat > "$app/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>BuildMachineOSBuild</key><string>$OS_BUILD</string>
  <key>CFBundleDevelopmentRegion</key><string>zh_CN</string>
  <key>CFBundleLocalizations</key>
  <array>
    <string>zh-Hans</string>
  </array>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>CFBundleIconName</key><string>AppIcon</string>
  <key>CFBundleIdentifier</key><string>$BUNDLE_ID</string>
  <key>CFBundleName</key><string>SpotPinyin</string>
  <key>CFBundleDisplayName</key><string>SpotPinyin</string>
  <key>CFBundleExecutable</key><string>SpotPinyinManager</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>$version</string>
  <key>CFBundleSupportedPlatforms</key>
  <array>
    <string>MacOSX</string>
  </array>
  <key>CFBundleVersion</key><string>$version</string>
  <key>DTCompiler</key><string>com.apple.compilers.llvm.clang.1_0</string>
  <key>DTPlatformBuild</key><string>$SDK_BUILD</string>
  <key>DTPlatformName</key><string>macosx</string>
  <key>DTPlatformVersion</key><string>$SDK_VER</string>
  <key>DTSDKBuild</key><string>$SDK_BUILD</string>
  <key>DTSDKName</key><string>macosx$SDK_VER</string>
  <key>DTXcode</key><string>$DT_XCODE</string>
  <key>DTXcodeBuild</key><string>$DT_XCODE_BUILD</string>
  <key>ITSAppUsesNonExemptEncryption</key><false/>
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
