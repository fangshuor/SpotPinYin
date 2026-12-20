# SpotPinyin

[简体中文文档](./README.zh-CN.md)

> **Search Chinese apps in Spotlight without switching your keyboard.**  
> No background processes. No extra permissions. Just Spotlight.

---

## Instant Spotlight Experience

Once synced, open native macOS Spotlight (`⌘ + Space` or `⌘ + Space → ⌘ + 1` Applications search) and type directly:

| Your Scenario | What You Type in Spotlight | Target Application |
| :--- | :--- | :--- |
| **1. English Keyboard (Pinyin / Initials)** | `bilibili`, `blbl`, `bili`, `b站` | **哔哩哔哩** (`/Applications/哔哩哔哩.app`) |
| **2. Chinese Input Method Active (Candidate Bar Open)** | `wei xin`, `w x`, `w e cha t` *(no keyboard switch!)* | **WeChat / 微信** (`/Applications/WeChat.app`) |
| **3. English macOS System Utilities in Pinyin** | `hdjsq`, `huodongjianshiqi` | **Activity Monitor / 活动监视器** |

> *Tip for GIF recordings when publishing:* Record 5-second clips of the three rows above (`blbl` → 哔哩哔哩, Chinese IME `wei xin` + double `Return` → WeChat, and `hdjsq` → Activity Monitor) and embed them here.

---

## Core Design Principles

- **Zero background daemons:** SpotPinyin is a CLI sync tool; nothing stays resident in memory or CPU after `spotpinyin sync` finishes.
- **Zero sensitive permissions:** Requires no Accessibility, Input Monitoring, Full Disk Access, or `sudo` privileges.
- **Zero modifications to original apps:** Never alters `Info.plist`, extended attributes, or code signatures of your installed applications.
- **Zero third-party dependencies:** Written in pure Swift using native Apple frameworks (`Foundation`, `AppKit`, `CoreServices`, `ImageIO`).
- **100% offline:** Makes no network requests.

---

## Headline Differentiator: Chinese IME Pre-Edit (`U+2006`) Compatibility

Most Pinyin launchers or scripts only consider plain ASCII strings (`bilibili` / `blbl`).  
In real life, Chinese Mac users often open Spotlight **while macOS Simplified Pinyin (`SCIM.ITABC`) is still active**. As you type, the floating IME candidate bar segments your keystrokes and injects **`U+2006` (Six-Per-Em Space)** between syllables:

| Raw Keystrokes | Live Marked Text in Spotlight (`U+2006`) | Native Spotlight | With SpotPinyin |
| :--- | :--- | :---: | :---: |
| `bilibili` | `bi li bi li` | No app match | Matches **哔哩哔哩** |
| `blbl` | `b l b l` | No app match | Matches **哔哩哔哩** |
| `weixin` | `wei xin` | No app match | Matches **微信 (WeChat)** |
| `Chrome` *(with `ime enable`)* | `ch r o me` / `ch ro` | No app match | Matches **Google Chrome** |
| `Cursor` *(with `ime enable`)* | `cu r so r` | No app match | Matches **Cursor** |

SpotPinyin's `ChineseIMESegmenter` models Mandarin 413-syllable greedy segmentation, nasal boundary ambiguity (`fang an` vs `fan gan`, `xian yu` vs `xi an yu`), and transient mid-typing prefixes, writing both `U+0020` and `U+2006` variants into `CFBundleAlternateNames`.  
*(Note: When the IME candidate bar is open, macOS's text input framework consumes the first `Return` to confirm raw letters and Spotlight uses the second `Return` to open the app—simply press `Return` twice without switching keyboards.)*

---

## Architecture & Safety Mechanisms

SpotPinyin generates lightweight ad-hoc signed `LSUIElement` proxy `.app` bundles in `~/Applications/SpotPinyin/`:

- **Disk footprint:** The universal `SpotPinyinLauncher` binary is ~110 KB (~55 KB per architecture). Including the locally extracted `.icns` icon and code signature, each generated proxy `.app` averages **~195 KB** (~12 MB total for 63 applications).
- **Launch forwarding:** `SpotPinyinLauncher` prefers the verified `SpotPinyinTargetPath` recorded at sync time (avoiding ambiguity when multiple copies exist) and falls back to `NSWorkspace.urlForApplication(withBundleIdentifier:)` if the original app was moved. Calling `NSWorkspace.openApplication` dispatches `kAEReopenApplication` (`rapp`) to reopen closed windows of running apps, typically completing IPC dispatch in **~35–90 ms** on Apple Silicon before exiting.
- **Smart duplicate reduction (`--naming auto`):**
  - If an app is already indexed by Spotlight in Chinese (e.g. `哔哩哔哩.app`), the proxy is named `Bilibili.app` and omits `"哔哩哔哩"` from `CFBundleAlternateNames`.
  - If an app is indexed in English on an `en_US` system (e.g. `WeChat.app` or `Activity Monitor.app`), the proxy is named `微信.app` / `活动监视器.app` and omits the English title.
  - Enabling English-IME bridges for pure-English apps (`spotpinyin ime enable Chrome`) creates a proxy sharing the English display name; keep global `english-ime` off by default and enable only for specific English apps you frequently type under Chinese IME.
- **Multi-layer file safety:**
  - Refuses dangerous top-level output directories (`/`, `/Applications`, `~/Applications`, `~/Desktop`, symlinks).
  - Never overwrites or deletes any `.app` unless it carries **both** `SpotPinyinManaged = true` and the `io.github.spotpinyin.proxy.*` bundle identifier prefix (enforced even under `--force`).
  - Stages and verifies `codesign` before performing atomic bundle replacement (`FileManager.replaceItemAt`), preserving existing proxies if signing or I/O fails.
  - Maintains isolated manifests and `flock` process locks per output directory.

---

## Installation

Verified on **macOS 27.2.1 (Build 26B131)**; supports **macOS 13.0+** on Apple Silicon (`arm64`) and Intel (`x86_64`).

### Option 1: Homebrew

```bash
# Install from local Formula (or tap once published):
brew install --formula ./Formula/spotpinyin.rb
spotpinyin sync
```

### Option 2: Prebuilt Universal Binary (GitHub Releases)

Download `spotpinyin-macos-universal.tar.gz` from GitHub Releases:

```bash
tar -xzf spotpinyin-macos-universal.tar.gz
# Note: Prebuilt release binaries use ad-hoc signing until Developer ID notarization is configured.
# If macOS Gatekeeper quarantines the downloaded archive, clear the quarantine attribute first:
xattr -dr com.apple.quarantine bin/spotpinyin libexec/SpotPinyinLauncher

mkdir -p ~/.local/bin ~/.local/libexec
cp bin/spotpinyin ~/.local/bin/spotpinyin
cp libexec/SpotPinyinLauncher ~/.local/libexec/SpotPinyinLauncher
spotpinyin sync
```

### Option 3: Build from Source

Requires Swift 5.10+ (Xcode or Command Line Tools):

```bash
git clone https://github.com/kevin/spotpinyin.git
cd spotpinyin
swift build -c release
BIN_DIR="$(swift build -c release --show-bin-path)"
"$BIN_DIR/spotpinyin" sync
```

---

## CLI Usage

```bash
# Preview discovered apps (scans up to 2 nested folder levels by default)
spotpinyin scan
spotpinyin scan --no-system

# Create or incrementally update Spotlight Pinyin proxies
spotpinyin sync

# Persist configuration settings (survives future sync / add / remove runs)
spotpinyin config show
spotpinyin config set system-apps false
spotpinyin config set naming auto
spotpinyin config set scan-depth 2

# Enable Chinese-IME candidate-box bridge only for specific pure-English apps
spotpinyin ime enable "Google Chrome" Cursor
spotpinyin ime disable Telegram
spotpinyin ime list

# Resolve shared short-alias collisions (e.g. assign 'ts' exclusively to 图书)
spotpinyin prefer ts 图书
spotpinyin prefer --list

# Add or remove custom aliases for any app
spotpinyin add "哔哩哔哩" bili b站
spotpinyin add CapCut jianying jy 剪映
spotpinyin remove CapCut jy

# Preview any mutating command safely without touching disk (--dry-run)
spotpinyin uninstall --dry-run
spotpinyin add "抖音" tiktok --dry-run

# Run comprehensive Spotlight index & signature verification across all proxies
spotpinyin doctor --verify-all

# Clean orphaned proxies or uninstall managed proxies
spotpinyin clean
spotpinyin uninstall          # Preserves ~/.config/spotpinyin
spotpinyin uninstall --purge  # Also deletes ~/.config/spotpinyin
```

---

## Testing & Release Packaging

SpotPinyin includes **137 automated XCTest cases** covering Pinyin polyphones, Traditional-to-Simplified normalization (`網易雲音樂`), built-in dictionary integrity audits, Chinese IME `U+2006` segmentation, bounded recursive scanning, overwrite/symlink protection, manifest isolation, `flock` concurrency, strict CLI flag validation, and real `SpotPinyinLauncher` binary execution:

```bash
swift test
./scripts/package-release.sh v0.2.0
```

---

## License

Released under the [MIT License](./LICENSE). Application icons are extracted locally on the user's Mac at sync time and are never redistributed in this repository.
