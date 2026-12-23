#!/usr/bin/env bash
set -euo pipefail

# Build & Package Sandboxed Mac App Store Edition of SpotPinyin (.app + .pkg).
#
# Usage:
#   1. Local Sandboxed verification build (uses Apple Development or ad-hoc cert):
#        ./scripts/build-mas-pkg.sh v0.2.0
#
#   2. Official App Store Connect submission package (.pkg for Transporter / xcrun altool):
#        APP_SIGN_ID="Apple Distribution: <Your Name> (<TEAM_ID>)" \
#        INSTALLER_SIGN_ID="3rd Party Mac Developer Installer: <Your Name> (<TEAM_ID>)" \
#        PROVISION_PROFILE="/path/to/SpotPinyin_Mac_App_Store.provisionprofile" \
#        BUNDLE_ID="io.github.fangshuor.spotpinyin" \
#        ./scripts/build-mas-pkg.sh v0.2.0

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT_DIR"

VERSION="${1:-0.2.0}"
VERSION="${VERSION#v}"
BUNDLE_ID="${BUNDLE_ID:-io.github.fangshuor.spotpinyin}"
ENTITLEMENTS="$ROOT_DIR/AppStore/SpotPinyin-MAS.entitlements"

detect_app_identity() {
  if [[ -n "${APP_SIGN_ID:-}" ]]; then echo "$APP_SIGN_ID"; return; fi
  local ids
  ids="$(security find-identity -v -p codesigning 2>/dev/null || true)"
  local mas
  mas="$(echo "$ids" | sed -n 's/.*"\(3rd Party Mac Developer Application:[^"]*\)".*/\1/p' | head -n 1)"
  if [[ -n "$mas" ]]; then echo "$mas"; return; fi
  local dist
  dist="$(echo "$ids" | sed -n 's/.*"\(Apple Distribution:[^"]*\)".*/\1/p' | head -n 1)"
  if [[ -n "$dist" ]]; then echo "$dist"; return; fi
  local dev
  dev="$(echo "$ids" | sed -n 's/.*"\(Apple Development:[^"]*\)".*/\1/p' | head -n 1)"
  if [[ -n "$dev" ]]; then echo "$dev"; return; fi
  echo "-"
}

detect_installer_identity() {
  if [[ -n "${INSTALLER_SIGN_ID:-}" ]]; then echo "$INSTALLER_SIGN_ID"; return; fi
  local ids
  ids="$(security find-identity -v 2>/dev/null || true)"
  local mac_inst
  mac_inst="$(echo "$ids" | sed -n 's/.*"\(Mac Installer Distribution:[^"]*\)".*/\1/p' | head -n 1)"
  if [[ -n "$mac_inst" ]]; then echo "$mac_inst"; return; fi
  local legacy_inst
  legacy_inst="$(echo "$ids" | sed -n 's/.*"\(3rd Party Mac Developer Installer:[^"]*\)".*/\1/p' | head -n 1)"
  if [[ -n "$legacy_inst" ]]; then echo "$legacy_inst"; return; fi
  echo ""
}

detect_provision_profile() {
  if [[ -n "${PROVISION_PROFILE:-}" ]]; then echo "$PROVISION_PROFILE"; return; fi
  local p
  for p in "$HOME"/Downloads/*.provisionprofile; do
    [[ -f "$p" ]] || continue
    if security cms -D -i "$p" 2>/dev/null | grep -Fq "$BUNDLE_ID"; then
      echo "$p"
      return
    fi
  done
  echo ""
}

APP_IDENTITY="$(detect_app_identity)"
INSTALLER_IDENTITY="$(detect_installer_identity)"
RESOLVED_PROFILE="$(detect_provision_profile)"
echo "==> [1/4] Building Universal Release SpotPinyinManager (arm64 + x86_64)..."
swift build -c release --product SpotPinyinManager -debug-info-format none --arch arm64 --arch x86_64
BIN_DIR="$(swift build -c release --product SpotPinyinManager -debug-info-format none --arch arm64 --arch x86_64 --show-bin-path)"

OUT_DIR="$ROOT_DIR/dist-mas"
rm -rf "$OUT_DIR"
mkdir -p "$OUT_DIR"
MAS_APP="$OUT_DIR/SpotPinyin.app"

echo "==> [2/4] Assembling Sandboxed Mac App Store bundle (CoreSpotlight backend, no embedded launcher emitter)..."
BUNDLE_ID="$BUNDLE_ID" \
INCLUDE_LAUNCHER=0 \
CODESIGN_IDENTITY="-" \
"$ROOT_DIR/scripts/bundle-manager.sh" "$BIN_DIR" "$MAS_APP" "$VERSION"

if [[ -n "$RESOLVED_PROFILE" ]]; then
  echo "    Embedding provisioning profile: $RESOLVED_PROFILE"
  cp "$RESOLVED_PROFILE" "$MAS_APP/Contents/embedded.provisionprofile"
fi

echo "==> [3/4] Signing with App Sandbox entitlements ($APP_IDENTITY)..."
SIGN_ARGS=(--force --entitlements "$ENTITLEMENTS" --sign "$APP_IDENTITY")
if [[ "$APP_IDENTITY" != "-" ]]; then
  SIGN_ARGS+=(--options runtime --timestamp)
fi
codesign --force ${APP_IDENTITY:+--sign "$APP_IDENTITY"} $([[ "$APP_IDENTITY" != "-" ]] && echo "--options runtime --timestamp") "$MAS_APP/Contents/MacOS/SpotPinyinManager"
codesign "${SIGN_ARGS[@]}" "$MAS_APP"
codesign --verify --deep --strict --verbose=2 "$MAS_APP"
echo "    Verified embedded Sandbox entitlements:"
codesign -d --entitlements :- "$MAS_APP" 2>/dev/null | plutil -p -

PKG_PATH="$OUT_DIR/SpotPinyin-MAS-$VERSION.pkg"
echo "==> [4/4] Building Mac App Store installer package ($PKG_PATH)..."
if [[ -n "$INSTALLER_IDENTITY" ]]; then
  echo "    Signing .pkg with: $INSTALLER_IDENTITY"
  productbuild --component "$MAS_APP" /Applications --sign "$INSTALLER_IDENTITY" "$PKG_PATH"
else
  echo "    (No Mac Installer Distribution certificate in Keychain yet; building unsigned .pkg preview)"
  productbuild --component "$MAS_APP" /Applications "$PKG_PATH"
fi

echo "==> Mac App Store artifacts ready in $OUT_DIR:"
ls -lh "$OUT_DIR"
if [[ "$APP_IDENTITY" == Apple\ Distribution:* || "$APP_IDENTITY" == 3rd\ Party\ Mac\ Developer\ Application:* ]] && [[ -n "$INSTALLER_IDENTITY" ]] && [[ -n "$RESOLVED_PROFILE" ]]; then
  echo "==> [READY FOR APP STORE UPLOAD] Drag $PKG_PATH into Transporter.app or upload with xcrun altool!"
fi
