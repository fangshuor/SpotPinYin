class Spotpinyin < Formula
  desc "Search Chinese apps in macOS Spotlight without switching your keyboard"
  homepage "https://github.com/kevin/spotpinyin"
  url "https://github.com/kevin/spotpinyin/releases/download/v0.2.0/spotpinyin-macos-universal.tar.gz"
  version "0.2.0"
  sha256 "6767e1c573a682cc80c939b011bc0ee67a8e278cdfd9963efd90748d5d387090"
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
