#!/usr/bin/env bash
set -euo pipefail

# One-click Apple Developer signing + optional Apple Notarization script for SpotPinyin.
#
# Usage:
#   1. Auto-detect certificate in Keychain and build + sign universal release:
#        ./scripts/sign-and-notarize.sh
#
#   2. Full Developer ID Application signing + Apple Notarization + Stapling:
#        xcrun notarytool store-credentials "SpotPinyinNotary" \
#          --apple-id "<your-apple-id>" --team-id "<your-team-id>" --password "<app-specific-password>"
#        NOTARY_PROFILE="SpotPinyinNotary" ./scripts/sign-and-notarize.sh

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT_DIR"

VERSION="${1:-0.2.0}"
VERSION="${VERSION#v}"

detect_identity() {
  if [[ -n "${CODESIGN_IDENTITY:-}" ]]; then
    echo "$CODESIGN_IDENTITY"
    return
  fi
  local identities
  identities="$(security find-identity -v -p codesigning 2>/dev/null || true)"
  local dev_id
  dev_id="$(echo "$identities" | sed -n 's/.*"\(Developer ID Application:[^"]*\)".*/\1/p' | head -n 1)"
  if [[ -n "$dev_id" ]]; then
    echo "$dev_id"
    return
  fi
  local apple_dev
  apple_dev="$(echo "$identities" | sed -n 's/.*"\(Apple Development:[^"]*\)".*/\1/p' | head -n 1)"
  if [[ -n "$apple_dev" ]]; then
    echo "$apple_dev"
    return
  fi
  echo "-"
}

# notarytool can exit 0 for a rejected submission, so require an explicit "Accepted".
notarize() {
  local log
  log="$(xcrun notarytool submit "$1" --keychain-profile "$NOTARY_PROFILE" --wait 2>&1)" || { echo "$log" >&2; return 1; }
  echo "$log"
  grep -q "status: Accepted" <<<"$log" || { echo "error: Apple did not accept $1" >&2; return 1; }
}

IDENTITY="$(detect_identity)"
echo "==> Selected Code Signing Identity: $IDENTITY"

CODESIGN_IDENTITY="$IDENTITY" ./scripts/package-release.sh "v$VERSION"

APP_PATH="$ROOT_DIR/dist/SpotPinyin.app"
ZIP_PATH="$ROOT_DIR/dist/SpotPinyin-macos-universal.zip"

echo "==> Inspecting signed app bundle..."
codesign --verify --deep --strict --verbose=2 "$APP_PATH"
codesign -dvvv "$APP_PATH" 2>&1 | grep -E "Authority=|TeamIdentifier=|Timestamp=|flags=" || true

if [[ "$IDENTITY" == Developer\ ID\ Application:* ]]; then
  if [[ -n "${NOTARY_PROFILE:-}" ]]; then
    echo "==> Submitting $ZIP_PATH for Apple Notarization using profile '$NOTARY_PROFILE'..."
    notarize "$ZIP_PATH"
    # Bare executables cannot be stapled; Gatekeeper looks their ticket up online.
    echo "==> Submitting the command-line binaries for Apple Notarization..."
    CLI_TMP="$(mktemp -d)"
    trap 'rm -rf "$CLI_TMP"' EXIT
    mkdir "$CLI_TMP/cli"
    tar -C "$CLI_TMP/cli" -xzf "$ROOT_DIR/dist/spotpinyin-macos-universal.tar.gz" bin libexec
    ditto -c -k "$CLI_TMP/cli" "$CLI_TMP/cli.zip"
    notarize "$CLI_TMP/cli.zip"
    echo "==> Stapling notarization ticket to SpotPinyin.app..."
    xcrun stapler staple "$APP_PATH"
    xcrun stapler validate "$APP_PATH"
    rm -f "$ZIP_PATH"
    COPYFILE_DISABLE=1 ditto -c -k --keepParent "$APP_PATH" "$ZIP_PATH"
    (cd "$ROOT_DIR/dist" && shasum -a 256 "$(basename "$ZIP_PATH")" > "$(basename "$ZIP_PATH").sha256")
    echo "==> Verifying Gatekeeper acceptance (spctl)..."
    spctl -a -vvv -t exec "$APP_PATH"
    echo "==> SUCCESS: SpotPinyin.app is Developer ID signed, Notarized, Stapled, and Gatekeeper-ready!"
  else
    echo "==> Signed with '$IDENTITY', but NOTARY_PROFILE is not set."
    echo "    To complete Apple Notarization, store credentials once and re-run:"
    echo "      xcrun notarytool store-credentials \"SpotPinyinNotary\" --apple-id \"<apple-id>\" --team-id \"<team-id>\" --password \"<app-specific-password>\""
    echo "      NOTARY_PROFILE=\"SpotPinyinNotary\" ./scripts/sign-and-notarize.sh"
  fi
elif [[ "$IDENTITY" == Apple\ Development:* ]]; then
  echo "==> NOTE: Signed with '$IDENTITY' (Hardened Runtime + Apple Timestamp)."
  echo "    This authentic Apple signature runs natively on your Mac and registered development devices."
  echo "    For public Gatekeeper distribution to external users, open:"
  echo "      Xcode -> Settings -> Accounts -> Manage Certificates -> '+' -> Developer ID Application"
  echo "    Then re-run ./scripts/sign-and-notarize.sh with NOTARY_PROFILE set."
fi
