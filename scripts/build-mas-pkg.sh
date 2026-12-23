#!/usr/bin/env bash
set -euo pipefail

# Build & Package Sandboxed Mac App Store Edition of SpotPinyin (.app + .pkg).
# Automatically detects Apple Distribution, Mac Installer Distribution, and ~/Downloads/*.provisionprofile.

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT_DIR"

VERSION="${1:-0.2.0}"
VERSION="${VERSION#v}"
BUNDLE_ID="${BUNDLE_ID:-io.github.fangshuor.spotpinyin}"
BASE_ENTITLEMENTS="$ROOT_DIR/AppStore/SpotPinyin-MAS.entitlements"
SDK_VER="$(xcrun --sdk macosx --show-sdk-version)"

detect_app_identity() {
  if [[ -n "${APP_SIGN_ID:-}" ]]; then echo "$APP_SIGN_ID"; return; fi
  local ids
  ids="$(security find-identity -v -p codesigning 2>/dev/null || true)"
  local dist
  dist="$(echo "$ids" | sed -n 's/.*"\(Apple Distribution:[^"]*\)".*/\1/p' | head -n 1)"
  if [[ -n "$dist" ]]; then echo "$dist"; return; fi
  local mas
  mas="$(echo "$ids" | sed -n 's/.*"\(3rd Party Mac Developer Application:[^"]*\)".*/\1/p' | head -n 1)"
  if [[ -n "$mas" ]]; then echo "$mas"; return; fi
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

echo "==> [1/4] Building Universal Release SpotPinyinManager (arm64 + x86_64, SDK $SDK_VER)..."
swift build -c release --product SpotPinyinManager -debug-info-format none \
  --arch arm64 --arch x86_64 \
  -Xlinker -platform_version -Xlinker macos -Xlinker 13.0 -Xlinker "$SDK_VER"
BIN_DIR="$(swift build -c release --product SpotPinyinManager -debug-info-format none --arch arm64 --arch x86_64 --show-bin-path)"

OUT_DIR="$ROOT_DIR/dist-mas"
rm -rf "$OUT_DIR"
mkdir -p "$OUT_DIR"
MAS_APP="$OUT_DIR/SpotPinyin.app"

echo "==> [2/4] Assembling Sandboxed Mac App Store bundle (CoreSpotlight backend + compiled Assets.car)..."
BUNDLE_ID="$BUNDLE_ID" \
INCLUDE_LAUNCHER=0 \
CODESIGN_IDENTITY="-" \
"$ROOT_DIR/scripts/bundle-manager.sh" "$BIN_DIR" "$MAS_APP" "$VERSION"

# Both slices must record the active macOS SDK (ITMS-90725). The linker normally does this already;
# rewrite only when it did not, because vtool drops the linker's own tool record.
EXEC_BIN="$MAS_APP/Contents/MacOS/SpotPinyinManager"
SLICE_SDKS="$(xcrun vtool -show-build "$EXEC_BIN" | awk '$1 == "sdk" { print $2 }' | sort -u)"
if [[ "$SLICE_SDKS" != "$SDK_VER" ]]; then
  TMP_ARM="$OUT_DIR/.arm64.slice"
  TMP_X86="$OUT_DIR/.x86_64.slice"
  lipo "$EXEC_BIN" -thin arm64 -output "$TMP_ARM"
  lipo "$EXEC_BIN" -thin x86_64 -output "$TMP_X86"
  xcrun vtool -set-build-version macos 13.0 "$SDK_VER" -replace -output "$TMP_ARM" "$TMP_ARM"
  xcrun vtool -set-build-version macos 13.0 "$SDK_VER" -replace -output "$TMP_X86" "$TMP_X86"
  lipo -create "$TMP_ARM" "$TMP_X86" -output "$EXEC_BIN"
  rm -f "$TMP_ARM" "$TMP_X86"
fi

MERGED_ENTITLEMENTS="$OUT_DIR/.merged-mas.entitlements"
cp "$BASE_ENTITLEMENTS" "$MERGED_ENTITLEMENTS"

if [[ -n "$RESOLVED_PROFILE" ]]; then
  echo "    Embedding provisioning profile: $RESOLVED_PROFILE"
  # Copy bytes only: cp would also carry over the download's extended attributes.
  cat "$RESOLVED_PROFILE" > "$MAS_APP/Contents/embedded.provisionprofile"
  python3 - "$RESOLVED_PROFILE" "$MERGED_ENTITLEMENTS" <<'PY'
import plistlib, subprocess, sys
prof_raw = subprocess.check_output(["security", "cms", "-D", "-i", sys.argv[1]])
prof = plistlib.loads(prof_raw)
prof_ent = prof.get("Entitlements", {})
with open(sys.argv[2], "rb") as f:
    ent = plistlib.load(f)
for key in ("com.apple.application-identifier", "com.apple.developer.team-identifier"):
    if key in prof_ent:
        ent[key] = prof_ent[key]
with open(sys.argv[2], "wb") as f:
    plistlib.dump(ent, f)
PY
fi

# A browser-downloaded profile carries com.apple.quarantine, which App Store Connect rejects (91109).
# Strip extended attributes before signing so the signature covers the final files.
xattr -cr "$MAS_APP"

echo "==> [3/4] Signing with App Sandbox & Team entitlements ($APP_IDENTITY)..."
SIGN_ARGS=(--force --entitlements "$MERGED_ENTITLEMENTS" --sign "$APP_IDENTITY")
if [[ "$APP_IDENTITY" != "-" ]]; then
  SIGN_ARGS+=(--timestamp)
fi
codesign "${SIGN_ARGS[@]}" "$MAS_APP"
rm -f "$MERGED_ENTITLEMENTS"

codesign --verify --deep --strict --verbose=2 "$MAS_APP"
echo "    Verified embedded Sandbox & App Store entitlements:"
codesign -d --entitlements :- "$MAS_APP" 2>/dev/null | plutil -p -

if xattr -r "$MAS_APP" | grep -q com.apple.quarantine; then
  echo "error: quarantined files remain in $MAS_APP" >&2
  exit 1
fi

PKG_PATH="$OUT_DIR/SpotPinyin-MAS-$VERSION.pkg"
echo "==> [4/4] Building signed Mac App Store installer package ($PKG_PATH)..."
if [[ -n "$INSTALLER_IDENTITY" ]]; then
  echo "    Signing .pkg with: $INSTALLER_IDENTITY"
  productbuild --component "$MAS_APP" /Applications --sign "$INSTALLER_IDENTITY" "$PKG_PATH"
  pkgutil --check-signature "$PKG_PATH"
else
  echo "    (No Mac Installer Distribution certificate in Keychain yet; building unsigned .pkg preview)"
  productbuild --component "$MAS_APP" /Applications "$PKG_PATH"
fi

echo "==> Mac App Store artifacts ready in $OUT_DIR:"
ls -lh "$OUT_DIR"
if [[ "$APP_IDENTITY" == Apple\ Distribution:* || "$APP_IDENTITY" == 3rd\ Party\ Mac\ Developer\ Application:* ]] && [[ -n "$INSTALLER_IDENTITY" ]] && [[ -n "$RESOLVED_PROFILE" ]]; then
  echo "==> [READY FOR APP STORE UPLOAD] $PKG_PATH is signed, sandboxed, and ready for Transporter / xcrun altool!"
fi
