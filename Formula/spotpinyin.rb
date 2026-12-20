class Spotpinyin < Formula
  desc "Add Pinyin, initials, and custom aliases to native macOS Spotlight"
  homepage "https://github.com/kevin/spotpinyin"
  url "https://github.com/kevin/spotpinyin/releases/download/v0.1.0/spotpinyin-macos-universal.tar.gz"
  sha256 "REPLACE_WITH_RELEASE_TARBALL_SHA256"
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

      Remove all generated proxies at any time without affecting your original apps:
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
