#!/usr/bin/env bash
set -euo pipefail

VERSION="${1:-0.2.0}"
VERSION="${VERSION#v}"
REPO="${GITHUB_REPOSITORY:-}"
[[ "$VERSION" =~ ^[0-9]+[.][0-9]+[.][0-9]+$ ]] || { echo "Expected vX.Y.Z" >&2; exit 1; }
if [[ -n "$REPO" && ! "$REPO" =~ ^[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+$ ]]; then
  echo "Expected GITHUB_REPOSITORY=owner/repo" >&2
  exit 1
fi

# Optional SwiftPM flag for runners that already sandbox the entire build.
spm() {
  local task="$1"
  [[ -z "${SPM_SANDBOX_FLAG:-}" || "$SPM_SANDBOX_FLAG" == "--disable-sandbox" ]] || exit 1
  shift
  swift "$task" ${SPM_SANDBOX_FLAG:+"$SPM_SANDBOX_FLAG"} "$@"
}

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT_DIR"

echo "==> [1/6] Running full automated test suite..."
spm test

echo "==> [2/6] Building Universal Release binaries (arm64 + x86_64)..."
spm build -c release -debug-info-format none --arch arm64 --arch x86_64
BIN_DIR="$(spm build -c release -debug-info-format none --arch arm64 --arch x86_64 --show-bin-path)"

echo "==> [3/6] Verifying architectures and ad-hoc code signatures..."
for bin_name in spotpinyin SpotPinyinLauncher SpotPinyinManager; do
  ARCHS="$(lipo -archs "$BIN_DIR/$bin_name")"
  echo "    $bin_name architectures: $ARCHS"
  if [[ "$ARCHS" != *"arm64"* || "$ARCHS" != *"x86_64"* ]]; then
    echo "ERROR: $bin_name is missing universal slices ($ARCHS)" >&2
    exit 1
  fi
done

WORK_DIR="$(mktemp -d "$ROOT_DIR/.build/package.XXXXXXXX")"
trap 'rm -rf "$WORK_DIR"' EXIT
STAGE_DIR="$WORK_DIR/stage"
DIST_DIR="$WORK_DIR/dist"
SMOKE_DIR="$WORK_DIR/install"
mkdir -p "$STAGE_DIR/bin" "$STAGE_DIR/libexec" "$DIST_DIR" "$SMOKE_DIR"
export COPYFILE_DISABLE=1

APP="$WORK_DIR/SpotPinyin.app"
scripts/bundle-manager.sh "$BIN_DIR" "$APP" "$VERSION"
ZIP="SpotPinyin-macos-universal.zip"
ditto -c -k --keepParent "$APP" "$DIST_DIR/$ZIP"
(cd "$DIST_DIR" && shasum -a 256 "$ZIP" > "$ZIP.sha256" && shasum -a 256 -c "$ZIP.sha256")
ditto -x -k "$DIST_DIR/$ZIP" "$SMOKE_DIR"
codesign --verify --deep --strict "$SMOKE_DIR/SpotPinyin.app"

cp "$BIN_DIR/spotpinyin" "$STAGE_DIR/bin/spotpinyin"
cp "$BIN_DIR/SpotPinyinLauncher" "$STAGE_DIR/libexec/SpotPinyinLauncher"
cp LICENSE README.md README.zh-CN.md "$STAGE_DIR/"

SIGN_ID="${CODESIGN_IDENTITY:--}"
SIGN_FLAGS=(--force --sign "$SIGN_ID")
if [[ "$SIGN_ID" != "-" ]]; then
  SIGN_FLAGS+=(--options runtime --timestamp)
fi
codesign "${SIGN_FLAGS[@]}" "$STAGE_DIR/bin/spotpinyin"
codesign "${SIGN_FLAGS[@]}" "$STAGE_DIR/libexec/SpotPinyinLauncher"
codesign --verify --strict "$STAGE_DIR/bin/spotpinyin"
codesign --verify --strict "$STAGE_DIR/libexec/SpotPinyinLauncher"

echo "==> [4/6] Creating release tarball and SHA256..."
TARBALL="$DIST_DIR/spotpinyin-macos-universal.tar.gz"
tar -C "$STAGE_DIR" -czf "$TARBALL" bin libexec LICENSE README.md README.zh-CN.md
SHA256="$(shasum -a 256 "$TARBALL" | awk '{print $1}')"
echo "$SHA256  spotpinyin-macos-universal.tar.gz" > "$TARBALL.sha256"
echo "    SHA256: $SHA256"

echo "==> [5/6] Generating dist/spotpinyin.rb with verified SHA256..."
if [[ -n "$REPO" ]]; then
  HOMEPAGE="https://github.com/$REPO"
  DOWNLOAD="$HOMEPAGE/releases/download/v$VERSION/spotpinyin-macos-universal.tar.gz"
else
  echo "Local build only. GitHub Actions supplies the repository for published assets."
  HOMEPAGE="file://$ROOT_DIR"
  DOWNLOAD="file://$ROOT_DIR/dist/spotpinyin-macos-universal.tar.gz"
fi
python3 - "$HOMEPAGE" "$DOWNLOAD" "$VERSION" "$SHA256" > "$DIST_DIR/spotpinyin.rb" <<'PYTHON'
from pathlib import Path
from urllib.parse import quote
import sys
template = Path("Formula/spotpinyin.rb.in").read_text()
for name, value in zip(["HOMEPAGE", "DOWNLOAD", "VERSION", "SHA256"], sys.argv[1:]):
    template = template.replace("@" + name + "@", quote(value, safe=":/"))
print(template, end="")
PYTHON
ruby -c "$DIST_DIR/spotpinyin.rb"
echo "==> [6/6] Verifying extracted release and companion lookup..."
(cd "$DIST_DIR" && shasum -a 256 -c spotpinyin-macos-universal.tar.gz.sha256)
tar -C "$SMOKE_DIR" -xzf "$TARBALL"
(
  cd "$SMOKE_DIR"
  for binary in bin/spotpinyin libexec/SpotPinyinLauncher; do
    codesign --verify --strict "$binary"
    cmp "$STAGE_DIR/$binary" "$binary"
  done
  [[ "$(bin/spotpinyin --version)" == "spotpinyin $VERSION" ]] || { echo "Tag and CLI version differ" >&2; exit 1; }
  bin/spotpinyin pinyin 網易雲音樂 | grep -q "wangyiyunyinyue"
  ln -s "$PWD/bin/spotpinyin" cli
  export CFFIXED_USER_HOME="$SMOKE_DIR/home"
  mkdir -p "$CFFIXED_USER_HOME"
  ./cli config show | grep -F "($CFFIXED_USER_HOME/.config/spotpinyin/config.json)"
  ./cli doctor --output-dir "$PWD/Preview" > doctor.log || true
  grep -F "[PASS] Launcher Binary: $PWD/libexec/SpotPinyinLauncher" doctor.log
  ./cli sync --dry-run --output-dir "$PWD/Preview" > preview.log
  test ! -e Preview
  test ! -e "$CFFIXED_USER_HOME/.config/spotpinyin"
  # Exercise installation and cleanup with disposable settings and a known test app.
  fixture="$CFFIXED_USER_HOME/Applications/ReleaseProbe.app/Contents"
  mkdir -p "$fixture"
  plutil -create xml1 "$fixture/Info.plist"
  plutil -insert CFBundleName -string ReleaseProbe "$fixture/Info.plist"
  plutil -insert CFBundleIdentifier -string io.spotpinyin.smoke "$fixture/Info.plist"
  ./cli add io.spotpinyin.smoke 发布验证 --no-sync
  ./cli sync --no-system --output-dir "$PWD/Preview" > first.log
  proxy="$PWD/Preview/发布验证.app"
  codesign --verify --strict "$proxy"
  "$proxy/Contents/MacOS/SpotPinyinLauncher" --resolve-only | grep -F ReleaseProbe.app
  ./cli sync --no-system --output-dir "$PWD/Preview" > second.log
  grep -Eq 'Updated: +0$' second.log
  ./cli uninstall --dry-run --output-dir "$PWD/Preview" > uninstall.log
  test -d "$proxy"
  ./cli uninstall --purge --output-dir "$PWD/Preview" >> uninstall.log
  test ! -e "$proxy"
  test -f "$fixture/Info.plist"
  plutil -create xml1 target.plist
  plutil -insert SpotPinyinTargetBundleID -string com.apple.calculator target.plist
  libexec/SpotPinyinLauncher --resolve-only --plist target.plist | grep -F 'Calculator.app'
)
mkdir -p "$ROOT_DIR/dist"
rm -rf "$ROOT_DIR/dist/SpotPinyin.app"
cp "$DIST_DIR"/* "$ROOT_DIR/dist/"
ditto -x -k "$ROOT_DIR/dist/$ZIP" "$ROOT_DIR/dist"
codesign --verify --deep --strict "$ROOT_DIR/dist/SpotPinyin.app"
echo "==> Release package ready in $ROOT_DIR/dist"
