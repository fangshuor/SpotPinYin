# SpotPinyin

<p align="center">
  <strong>Search and launch Chinese &amp; localized apps in native macOS Spotlight without switching keyboards.</strong><br/>
  Zero background daemons · Zero sensitive permissions · 100% native offline Swift · One-click zero-residue uninstall
</p>

<p align="center">
  <a href="https://github.com/fangshuor/SpotPinYin/actions/workflows/ci.yml"><img src="https://github.com/fangshuor/SpotPinYin/actions/workflows/ci.yml/badge.svg" alt="CI Status" /></a>
  <a href="https://github.com/fangshuor/SpotPinYin/releases"><img src="https://img.shields.io/github/v/release/fangshuor/SpotPinYin?include_prereleases&label=Release" alt="Latest Release" /></a>
  <img src="https://img.shields.io/badge/macOS-13.0%2B%20(Universal)-black?logo=apple" alt="macOS 13+" />
  <img src="https://img.shields.io/badge/Swift-5.10%2B-F05138?logo=swift&logoColor=white" alt="Swift 5.10+" />
  <a href="./LICENSE"><img src="https://img.shields.io/badge/License-MIT-blue.svg" alt="MIT License" /></a>
</p>

<p align="center">
  <a href="./README.zh-CN.md">简体中文文档</a> ·
  <a href="https://github.com/fangshuor/SpotPinYin/releases/latest">Download Latest Release</a> ·
  <a href="#cli-reference">CLI Reference</a> ·
  <a href="#one-click-clean-uninstall">Uninstall</a> ·
  <a href="#copyright-license--trademark-notice">Legal &amp; Trademarks</a>
</p>

---

## Why SpotPinyin?

Bilingual Mac users hit three recurring friction points every day when pressing `⌘ + Space` to open apps in macOS Spotlight:

| Everyday Friction | Default macOS Spotlight | What You Type with SpotPinyin | Matched & Launched App |
| :--- | :--- | :--- | :--- |
| **1. English keyboard active, launching a Chinese app** | Forces switching IME to type Hanzi | `bilibili`, `blbl`, `bili`, `b站` | **哔哩哔哩** (`/Applications/哔哩哔哩.app`) |
| **2. Chinese Pinyin IME active (candidate bar open)** | IME injects `U+2006` syllable spaces, breaking matches | `wei xin`, `w x`, `q q`, `w p s` | **WeChat / QQ / WPS Office** |
| **3. English macOS UI or English-named Chinese bundles** | `WeChat`, `CapCut`, `DingTalk`, `Activity Monitor` lack Pinyin keywords | `wx`, `jy` / `jianying`, `dd`, `hdjsq`, `fd`, `yscfw` | **WeChat / CapCut (剪映) / DingTalk / Activity Monitor / Finder / Keychain Access** |

Unlike heavy third-party launcher replacements, SpotPinyin **never hijacks your hotkeys, never replaces Spotlight, and runs zero background daemons**. Once synced, quit the app — macOS's native Spotlight index handles everything with zero runtime CPU or memory overhead.

---

## Key Highlights

- **Zero Background Daemons**: Quit the manager or CLI after syncing; everyday searching consumes **0% CPU and 0 MB RAM**.
- **Zero Sensitive Permissions**: Requires no Accessibility, Input Monitoring, Full Disk Access, or `sudo` privileges.
- **Zero Modifications to Original Apps**: Never touches `Info.plist`, extended attributes, or code signatures of installed applications — automatic updates and Gatekeeper checks continue untouched.
- **Chinese IME Pre-Edit (`U+2006`) Segmentation**: Models macOS Simplified Pinyin (`SCIM.ITABC`) syllable splitting — including `U+2006` Six-Per-Em Space insertion and ambiguous nasal/hiatus boundaries (`fang an` vs `fan gan`, `xian yu` vs `xi an yu`) — so Spotlight matches live even before committing IME text.
- **100% Out-of-the-Box Mainstream Chinese Mac App Coverage**:
  - Reads `InfoPlist.loctable`, Simplified/Traditional `.lproj/InfoPlist.strings`, and modern macOS Cryptex/CoreServices system bundles (**Safari, Finder, Keychain Access, App Store, Activity Monitor, System Settings**, etc.).
  - Built-in dictionary & bundle-identifier fallback for **80+ mainstream Chinese Mac apps** — even Electron/cross-platform apps with English `.app` bundle names (`WeChat.app`, `QQ.app`, `WPS Office.app`, `CapCut.app`, `DingTalk.app`, `Feishu.app`, `NeteaseMusic.app`, `BaiduNetdisk_mac.app`, `aDrive.app`, `Nutstore.app`, `ToDesk.app`, `Bob.app`) work out of the box, while keeping pure global English tools (`Xcode`, `Chrome`, `Cursor`) strictly opt-in.
  - **Mandarin Polyphone & Traditional Chinese Accuracy**: Accurately resolves `音乐 (yue)`, `银行 (hang)`, `重庆 (chong)`, `长桥/长沙 (chang)`, `调度 (diao)`, `便笺 (bian)`, `番茄 (qie)`, `薄荷 (bo)`, `弹唱/弹窗 (tan)`, `拓词 (tuo)`, bidirectional `lv`/`lu` (`旅行`), and Traditional-to-Simplified normalization (`網易雲音樂 → wangyiyunyinyue / wyy`).
- **Native SwiftUI Manager + Full-Featured CLI**: Shared configuration and `flock` concurrency protection, live Spotlight index query verification, short-alias conflict assignment, undo history, and **one-click zero-residue removal**.

---

## Installation & Quick Start

Supports **macOS 13 Ventura and later** (Universal `arm64` + `x86_64` native binaries).

### Option 1: Native macOS Manager App (Recommended)

1. Download **`SpotPinyin-macos-universal.zip`** from [GitHub Releases](https://github.com/fangshuor/SpotPinYin/releases/latest), extract it, move `SpotPinyin.app` into `/Applications`, and open it.
   > *Note: Prebuilt GitHub community builds may not carry Apple notarization yet. If Gatekeeper prompts on first launch, Control-click `SpotPinyin.app` → **Open**, or build locally from source below.*
2. The window opens in **read-only preview mode** (Simplified Chinese UI):
   - Use the sidebar (`⌘F`) to filter by **已选 (Selected)**, **全部 (All)**, or **冲突 (Conflicts)**. Switch to **全部** to add Chinese aliases or IME support for any English app.
   - Click any suggested keyword chip on the detail pane to verify live Spotlight indexing on your Mac, or assign shared short initials (e.g. `ts`) to a specific app.
3. Click **核对更改… (Review Changes)** (`⌘S`), inspect the planned additions/updates/removals, and click **保存并同步 (Save & Sync)**.
4. Quit `SpotPinyin.app`, press `⌘ + Space`, and type `wx`, `blbl`, `wyy`, `jy`, `fd`, or `hdjsq`!

### Option 2: Universal CLI Binary

Download `spotpinyin-macos-universal.tar.gz` and its `.sha256` checksum from [GitHub Releases](https://github.com/fangshuor/SpotPinYin/releases/latest):

```bash
(
  set -e
  shasum -a 256 -c spotpinyin-macos-universal.tar.gz.sha256
  stage="$(mktemp -d)"
  tar -xzf spotpinyin-macos-universal.tar.gz -C "$stage"
  mkdir -p "$HOME/.local/bin" "$HOME/.local/libexec"
  install -m 755 "$stage/bin/spotpinyin" "$HOME/.local/bin/"
  install -m 755 "$stage/libexec/SpotPinyinLauncher" "$HOME/.local/libexec/"
  "$HOME/.local/bin/spotpinyin" sync --dry-run
)

export PATH="$HOME/.local/bin:$PATH"
spotpinyin sync
```

### Option 3: Build from Source (Zero External Dependencies)

Requires Xcode or Command Line Tools with Swift 5.10+:

```bash
git clone https://github.com/fangshuor/SpotPinYin.git
cd SpotPinYin

# Build & bundle SpotPinyin.app locally
swift build -c release
stage="$(mktemp -d)"
./scripts/bundle-manager.sh "$(swift build -c release --show-bin-path)" "$stage/SpotPinyin.app" 0.2.0
open "$stage"

# Or run the CLI directly
"$(swift build -c release --show-bin-path)/spotpinyin" sync
"$(swift build -c release --show-bin-path)/spotpinyin" doctor --verify-all
```

---

## Architecture & Multi-Layer File Safety

- **Dual Indexing Backends**:
  - **Direct / CLI Edition**: Generates ultra-lightweight (~195 KB each) `LSUIElement` proxy `.app` bundles in `~/Applications/SpotPinyin/` with `CFBundleAlternateNames` for native Top-Hit Application ranking in Spotlight.
  - **App Sandbox (Mac App Store) Edition**: Automatically switches to Apple's `CoreSpotlight` (`CSSearchableIndex`) + `NSUserActivity` launch forwarding inside the sandbox container without emitting external executables.
- **Strict File-System Guards**:
  - Blocks dangerous top-level output paths (`/`, `/Applications`, `~/Applications`, `~/Desktop`, `~/Documents`, symlinks).
  - Requires **both** `SpotPinyinManaged == true` and `io.github.spotpinyin.proxy.*` before overwriting or deleting any `.app` bundle (even with `--force`).
  - Stages bundles in a temporary path, verifies `codesign --verify --deep --strict`, atomically swaps via `FileManager.replaceItemAt`, and cleans obsolete proxies last.
  - Smart duplicate suppression (`--naming auto`) avoids showing duplicate identical display names alongside your original apps.

---

## One-Click Clean Uninstall

- **In `SpotPinyin.app`**: Click **一键移除… (One-Click Remove)** directly in the bottom bar (or `File → 移除所有快捷方式…`). Optionally check **"同时清除个人设置与自定义别名（彻底卸载无残留）"** to wipe `~/.config/spotpinyin` as well, unregister all LaunchServices entries, and remove `~/Applications/SpotPinyin/` cleanly before dragging `SpotPinyin.app` to the Trash.
- **Via CLI**:
  ```bash
  spotpinyin uninstall --dry-run   # Preview removals without touching disk
  spotpinyin uninstall             # Remove all proxy apps, keep ~/.config/spotpinyin
  spotpinyin uninstall --purge     # Complete zero-residue removal including config
  ```

---

## CLI Reference

```bash
spotpinyin scan [--no-system] [--json]
spotpinyin sync [--dry-run] [--force]
spotpinyin config <show|set|reset>
spotpinyin ime <enable|disable|list> [App ...]
spotpinyin prefer <alias> <App> | --list | --clear <alias>
spotpinyin add <App-or-BundleID> <alias1> [alias2 ...] [--dry-run]
spotpinyin remove <App-or-BundleID> [alias1 ...] [--dry-run]
spotpinyin exclude <App-or-BundleID>
spotpinyin include <App-or-BundleID>
spotpinyin doctor [--verify-all | --verify <keyword>]
spotpinyin pinyin "<Chinese text>"
spotpinyin clean [--dry-run]
spotpinyin uninstall [--purge] [--dry-run]
```

---

## Testing & Packaging

Includes **164 automated XCTest cases** validating Pinyin polyphone rules, dictionary non-shadowing audits, Traditional Chinese normalization, `U+2006` IME segmentation, symlink/overwrite protection, manifest isolation, `flock` concurrency, `CoreSpotlight` sandbox lifecycle, and real `SpotPinyinLauncher` binary execution:

```bash
swift test
./scripts/package-release.sh v0.2.0
./scripts/build-mas-pkg.sh v0.2.0
```

---

## Copyright, License & Trademark Notice

- **Open-Source License**: Released under the [MIT License](./LICENSE), Copyright © 2026 Enze Liu (`fangshuor`) and SpotPinyin Contributors.
- **Privacy & Zero Asset Redistribution**:
  - SpotPinyin operates **100% offline** with zero network requests, telemetry, or data collection (see [Resources/PrivacyInfo.xcprivacy](./Resources/PrivacyInfo.xcprivacy)).
  - **No third-party application icons or proprietary assets are stored or redistributed** in this repository or its release archives; icons are read locally on the user's Mac from applications already installed on disk.
- **Trademark Attribution & Non-Affiliation**:
  - `Apple`, `macOS`, `Spotlight`, `Finder`, `Safari`, `App Store`, and `Keychain` are trademarks of Apple Inc., registered in the U.S. and other countries.
  - All third-party product names and bundle identifiers referenced in built-in phonetic mappings are the property of their respective owners and are used strictly for local interoperability and nominative phonetic indexing.
  - **SpotPinyin is an independent open-source project and is not affiliated with, endorsed by, or sponsored by Apple Inc. or any third-party software vendor.**
