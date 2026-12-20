#!/usr/bin/env bash
set -euo pipefail

VERSION="${1:-0.2.0}"
VERSION="${VERSION#v}"
REPO="${GITHUB_REPOSITORY:-kevin/spotpinyin}"

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT_DIR"

echo "==> [1/6] Running full automated test suite..."
swift test

echo "==> [2/6] Building Universal Release binaries (arm64 + x86_64)..."
swift build -c release --arch arm64 --arch x86_64
BIN_DIR="$(swift build -c release --arch arm64 --arch x86_64 --show-bin-path)"

echo "==> [3/6] Verifying architectures and ad-hoc code signatures..."
for bin_name in spotpinyin SpotPinyinLauncher; do
  ARCHS="$(lipo -archs "$BIN_DIR/$bin_name")"
  echo "    $bin_name architectures: $ARCHS"
  if [[ "$ARCHS" != *"arm64"* || "$ARCHS" != *"x86_64"* ]]; then
    echo "ERROR: $bin_name is missing universal slices ($ARCHS)" >&2
    exit 1
  fi
done

STAGE_DIR="$ROOT_DIR/.build/release-stage"
DIST_DIR="$ROOT_DIR/dist"
rm -rf "$STAGE_DIR" "$DIST_DIR"
mkdir -p "$STAGE_DIR/bin" "$STAGE_DIR/libexec" "$DIST_DIR"

cp "$BIN_DIR/spotpinyin" "$STAGE_DIR/bin/spotpinyin"
cp "$BIN_DIR/SpotPinyinLauncher" "$STAGE_DIR/libexec/SpotPinyinLauncher"
cp LICENSE README.md README.zh-CN.md "$STAGE_DIR/"

codesign --force --sign - "$STAGE_DIR/bin/spotpinyin"
codesign --force --sign - "$STAGE_DIR/libexec/SpotPinyinLauncher"
codesign --verify --strict "$STAGE_DIR/bin/spotpinyin"
codesign --verify --strict "$STAGE_DIR/libexec/SpotPinyinLauncher"

echo "==> [4/6] Creating release tarball and SHA256..."
TARBALL="$DIST_DIR/spotpinyin-macos-universal.tar.gz"
tar -C "$STAGE_DIR" -czf "$TARBALL" bin libexec LICENSE README.md README.zh-CN.md
SHA256="$(shasum -a 256 "$TARBALL" | awk '{print $1}')"
echo "$SHA256  spotpinyin-macos-universal.tar.gz" > "$TARBALL.sha256"
echo "    SHA256: $SHA256"

echo "==> [5/6] Generating Formula/spotpinyin.rb with verified SHA256..."
cat > "$ROOT_DIR/Formula/spotpinyin.rb" <<EOF
class Spotpinyin < Formula
  desc "Search Chinese apps in macOS Spotlight without switching your keyboard"
  homepage "https://github.com/${REPO}"
  url "https://github.com/${REPO}/releases/download/v${VERSION}/spotpinyin-macos-universal.tar.gz"
  version "${VERSION}"
  sha256 "${SHA256}"
  license "MIT"

  depends_on :macos

  def install
    bin.install "bin/spotpinyin"
    libexec.install "libexec/SpotPinyinLauncher"
  end

  def caveats
    <<~EOS
      Generate Spotlight Pinyin search proxies for your installed Chinese & localized apps:
        spotpinyin sync

      Verify Spotlight indexing health at any time:
        spotpinyin doctor --verify-all

      Remove all generated proxies without affecting your original apps:
        spotpinyin uninstall
    EOS
  end

  test do
    assert_match "spotpinyin", shell_output("#{bin}/spotpinyin --version")
    output = shell_output("#{bin}/spotpinyin pinyin 网易云音乐")
    assert_match "wangyiyunyinyue", output
    assert_match "wyyyy", output
  end
end
EOF
cp "$ROOT_DIR/Formula/spotpinyin.rb" "$DIST_DIR/spotpinyin.rb"

echo "==> [6/6] Running post-package installation acceptance smoke test..."
SMOKE_DIR="$(mktemp -d)"
trap 'rm -rf "$SMOKE_DIR" "$STAGE_DIR"' EXIT
tar -C "$SMOKE_DIR" -xzf "$TARBALL"
"$SMOKE_DIR/bin/spotpinyin" --version
"$SMOKE_DIR/bin/spotpinyin" pinyin 網易雲音樂 | grep -q "wangyiyunyinyue"
echo "==> Release package ready in $DIST_DIR"
