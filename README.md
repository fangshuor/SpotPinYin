# SpotPinyin

[简体中文文档](./README.zh-CN.md)

**Add Pinyin, initials, and custom aliases to native macOS Spotlight.**  
No background daemon. No replacement launcher. No modifications to your original applications.

---

## Why SpotPinyin?

If you run macOS (especially in English locale `en_US`) while using Chinese applications like **哔哩哔哩**, **抖音**, **微信**, **网易云音乐**, or **飞书**, native Spotlight (`⌘ + Space` and `⌘ + Space → ⌘ + 1` Applications search) has two painful gaps:

1. **No Pinyin or initials matching for Chinese app titles:** Typing `bilibili`, `blbl`, `bili`, `douyin`, or `dy` fails to match installed apps (`哔哩哔哩.app`, `抖音.app`) and instead offers to search the App Store or the web.
2. **English-locale macOS hides Chinese localized names from Spotlight:** On an `en_US` Mac, `WeChat.app` is indexed only as `"WeChat"`—even typing `"微信"` in Chinese (let alone `weixin` or `wx`) returns zero Spotlight application matches. Likewise, you cannot open system utilities like `Activity Monitor` or `Disk Utility` by typing `huodongjianshiqi` (`hdjsq`) or `cipangongju` (`cpgj`).

**SpotPinyin** solves both problems natively without running a background daemon, without Accessibility/input-monitoring permissions, and without touching or breaking the code signature of any original `.app` bundle.

---

## How It Works

SpotPinyin scans your installed applications (`/Applications`, `~/Applications`, and optionally `/System/Applications`), extracts Chinese names (supporting both `.lproj/InfoPlist.strings` and modern macOS compiled `InfoPlist.loctable`), converts them via Apple's native `CFStringTransform` paired with a built-in polyphone & app dictionary, and generates lightweight (~50 KB), ad-hoc signed `LSUIElement` proxy `.app` bundles inside `~/Applications/SpotPinyin/`.

Each proxy bundle:
- Declares full Pinyin, initials, natural prefixes, and custom aliases via Apple's native `CFBundleAlternateNames` (the same mechanism Apple uses to map `"iCal"` to `Calendar.app`).
- Sets `LSUIElement = true` so launching via Spotlight produces **zero extra Dock icon bounce** and **zero menu-bar flicker**.
- Resolves the target app by `CFBundleIdentifier` first (with path fallback) and opens it via `NSWorkspace.openApplication`, properly dispatching `kAEReopenApplication` (`rapp`) to reopen closed windows of already-running apps before exiting in `<20 ms`.
- Uses **Locale-Aware Zero-Duplicate Naming (`--naming auto`)**:
  - If the original app is already indexed in Chinese (e.g. `哔哩哔哩.app`), the proxy is named `Bilibili.app` and omits `"哔哩哔哩"` from its alternate names—searching Chinese shows only the original app; searching Pinyin shows only the proxy.
  - If the original app is indexed in English (e.g. `WeChat.app` or `Activity Monitor.app` on `en_US` macOS), the proxy is named `微信.app` / `活动监视器.app`—searching English shows only the original app; searching Chinese or Pinyin shows only the proxy.

---

## Installation

### Build from Source (Zero Third-Party Dependencies)

Requires macOS 13+ and Swift 5.10+ (Xcode or Command Line Tools):

```bash
git clone https://github.com/kevin/spotpinyin.git
cd spotpinyin
swift build -c release
```

Install locally to `/usr/local/bin` (or `~/.local/bin`):

```bash
BIN_DIR="$(swift build -c release --show-bin-path)"
mkdir -p ~/.local/bin ~/.local/libexec
cp "$BIN_DIR/spotpinyin" ~/.local/bin/spotpinyin
cp "$BIN_DIR/SpotPinyinLauncher" ~/.local/libexec/SpotPinyinLauncher
```

### Homebrew (via Formula)

```bash
brew install --formula ./Formula/spotpinyin.rb
```

---

## Quick Start

```bash
# 1. Preview discovered Chinese & localized apps and their Pinyin aliases
spotpinyin scan

# 2. Preview only user-installed apps (excluding /System/Applications)
spotpinyin scan --no-system

# 3. Generate / incrementally update Spotlight Pinyin proxy apps
spotpinyin sync

# 4. Add custom aliases to any app (works for Chinese or English apps)
spotpinyin add "哔哩哔哩" bili b站
spotpinyin add CapCut jianying jy 剪映

# 5. Exclude a specific app from proxy generation
spotpinyin exclude com.apple.Chess

# 6. Run health & Spotlight index diagnostics
spotpinyin doctor --verify bilibili

# 7. Clean orphaned proxies after uninstalling original apps
spotpinyin clean

# 8. Completely remove all generated proxies and restore original state
spotpinyin uninstall
```

---

## Built-in Polyphone & App Dictionary

macOS's raw `CFStringTransformMandarinLatin` mispronounces common multi-reading characters in application names (e.g., `网易云音乐 → yinle`, `重庆银行 → yinxing`, `高德地图 → detu`).

SpotPinyin layers:
1. **User overrides** (`~/.config/spotpinyin/config.json`)
2. **Curated dictionary** of 75+ popular Chinese macOS applications (`Sources/SpotPinyinCore/BuiltinDictionary.swift`)
3. **120+ context-aware phrase polyphone rules** (`音乐 → yin yue`, `银行 → yin hang`, `地图 → di tu`, `重庆 → chong qing`, `调度 → diao du`, `便笺 → bian jian`, etc.)
4. **Native `CFStringTransform` + `ü → v` keyboard variant generation** (e.g. `绿洲` matches both `luzhou` and `lvzhou`)
5. **Chinese IME pre-edit `U+2006` (Six-Per-Em Space) tolerance**: When macOS Simplified Pinyin (`SCIM.ITABC`) is active, its floating candidate bar injects `U+2006` syllable separators (`bi li bi li`, `b l b l`, `sa fa ri`, `ch r o me`) into Spotlight's search field. SpotPinyin simulates Mandarin IME segmentation and writes both `U+0020` and `U+2006` variants—plus optional `--english-ime` support for pure-English apps (`Chrome`, `Cursor`, `Telegram`).

Test any string directly:

```bash
spotpinyin pinyin 网易云音乐
```

---

## Privacy & Security

- **Zero background processes:** Runs only when you invoke `spotpinyin` in the terminal.
- **Zero special permissions:** Requires no Accessibility, Input Monitoring, Full Disk Access, or `sudo` privileges.
- **Zero network access:** 100% offline native Swift & Apple system frameworks (`Foundation`, `AppKit`, `CoreServices`, `ImageIO`).
- **Original apps untouched:** Never modifies `Info.plist`, extended attributes, or code signatures of your installed apps. Icons are extracted locally at sync time and never redistributed in this repository.

---

## License

Released under the [MIT License](./LICENSE).
