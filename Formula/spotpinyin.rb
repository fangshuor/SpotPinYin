class Spotpinyin < Formula
  desc "Search Chinese apps in macOS Spotlight without switching your keyboard"
  homepage "https://github.com/kevin/spotpinyin"
  url "https://github.com/kevin/spotpinyin/releases/download/v0.2.0/spotpinyin-macos-universal.tar.gz"
  version "0.2.0"
  sha256 "9027b62fd5c3842c632114c23057d35552d61450f53b5c59f589aa273efc692c"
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
