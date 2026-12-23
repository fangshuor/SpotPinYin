# SpotPinyin — Mac App Store 上架打包与元数据配置手册

本目录提供符合 Apple **App Store Review Guidelines（2.4.5 App Sandbox、2.5.2 自包含二进制、5.1.1 Privacy Manifest、5.2.5 商标与原创图标规范）** 的完整沙盒版配置与一键上架脚本。

---

## 一、双版本技术架构对照

| 维度 | GitHub Release / Homebrew 直装版 | Mac App Store 沙盒版 (`dist-mas/`) |
| :--- | :--- | :--- |
| **适用渠道** | GitHub Releases 下载、Homebrew 安装 | Mac App Store 官方商店上架 |
| **App Sandbox 沙盒** | 关闭（直接写入 `~/Applications/SpotPinyin/`） | **开启**（`com.apple.security.app-sandbox = true`） |
| **Spotlight 索引后端** | 原生轻量 `LSUIElement` `.app` 代理包（`CFBundleAlternateNames`） | Apple 官方 `CoreSpotlight`（`CSSearchableIndex` + `NSUserActivity`） |
| **子进程 / 动态签名** | 调用系统 `codesign` 与 `mdimport` | **零外部二进制释放、零 `codesign` 调用**（`INCLUDE_LAUNCHER=0`） |
| **隐私清单 (`PrivacyInfo.xcprivacy`)** | 已内置（零追踪、零数据收集、`CA92.1` 窗口尺寸记忆） | 已内置（通过 `ITMS-91053` 静态扫描校验） |
| **自定义目录授权** | 直接读取本地应用目录 | 默认自动只读扫描 `/Applications` 与系统应用；支持 `NSOpenPanel` 安全书签授权额外目录 |

---

## 二、3 步完成 Mac App Store 正式打包与上传

确保你拥有有效的 Apple Developer Program 付费开发者账号，按以下 3 步即可上传至 App Store Connect：

### 第 1 步：在 Xcode 下载上架证书并注册 Bundle ID
1. 打开 **Xcode → Settings (`⌘,`) → Accounts**，选中你的开发者账号 → 点击 **`Manage Certificates…`** → 点击左下角 **`+`**：
   - 添加 **`Apple Distribution`**（或 `3rd Party Mac Developer Application`）
   - 添加 **`Mac Installer Distribution`**（或 `3rd Party Mac Developer Installer`）
2. 登录 [Apple Developer Identifiers](https://developer.apple.com/account/resources/identifiers/list)：
   - 新建 App ID，Platform 选 **macOS**，Bundle ID 填 **`io.github.fangshuor.spotpinyin`**（或你自定义的逆向域名）。
3. 在 [Profiles](https://developer.apple.com/account/resources/profiles/list) 新建 **Mac App Store** 类型的 Provisioning Profile，关联上述 App ID 并下载到本地（假设保存为 `~/Downloads/SpotPinyin_MAS.provisionprofile`）。

### 第 2 步：一键构建沙盒版 `.app` 与 `.pkg` 安装包
```bash
APP_SIGN_ID="Apple Distribution: <Your Name> (<YOUR_TEAM_ID>)" \
INSTALLER_SIGN_ID="3rd Party Mac Developer Installer: <Your Name> (<YOUR_TEAM_ID>)" \
PROVISION_PROFILE="$HOME/Downloads/SpotPinyin_MAS.provisionprofile" \
BUNDLE_ID="io.github.fangshuor.spotpinyin" \
./scripts/build-mas-pkg.sh v0.2.0
```
执行完成后，会在 `dist-mas/SpotPinyin-MAS-0.2.0.pkg` 生成已签名好的正式上架包。

### 第 3 步：通过 Transporter 上传至 App Store Connect
1. 在 [App Store Connect](https://appstoreconnect.apple.com/) 点击 **我的 App → `+` → 新建 App**（平台选 **macOS**，套装 ID 选 `io.github.fangshuor.spotpinyin`）。
2. 打开 Mac 上的 **Transporter.app**（可在 Mac App Store 免费下载），拖入 `dist-mas/SpotPinyin-MAS-0.2.0.pkg`，点击 **交付（Deliver）** 即可。

---

## 三、App Store Connect 商店文案（可直接复制粘贴）

### 简体中文（主语言 `zh-Hans`）
- **App 名称**：`SpotPinyin - 拼音搜索应用`
  *（备选名称，若审核员提示避免包含 Spot 前缀，可改用：`拼音直搜 - 应用拼音检索助手`）*
- **副标题（30 字内）**：`无需切换输入法，拼音与首字母秒搜本机应用`
- **类别**：主类别 `工具（Utilities）` · 次类别 `效率（Productivity）`
- **宣传文本（170 字内）**：
  `无需切换中英文键盘！支持全拼、首字母缩写及中文输入法候选框预编辑（U+2006 分词）直搜本机应用。零后台常驻进程、零敏感权限、100% 离线运行，支持一键无痕移除。`
- **关键词（100 字符内，英文逗号分隔）**：
  `拼音,搜索,启动器,首字母,效率,输入法,快捷方式,工具,pinyin,launcher,search,utility,shortcut`
- **描述**：
  ```text
  在 Mac 上打开系统搜索找中文应用时，你是否经常遇到这些烦恼：
  • 当前处于英文键盘，想开「哔哩哔哩」「网易云音乐」「企业微信」，不得不先切输入法打汉字？
  • 当前处于中文拼音输入法，直接敲 blbl 或 weixin，因为候选框自动插入音节分隔空格导致搜不到？
  • 使用英文界面 macOS，想用拼音搜「活动监视器」「系统设置」「钥匙串访问」却找不到入口？

  SpotPinyin 为本机已安装应用建立精准的汉语拼音、首字母与输入法分词检索索引：

  【核心特性】
  • 全拼、首字母与常用简称：支持 weixin / wx、bilibili / blbl / b站、wangyiyun / wyy 等自然拼写，内置多音字词典（音乐 yue、银行 hang、重庆 chong、薄荷 bo、番茄 qie）与繁简自动归一。
  • 中文输入法候选框兼容：针对 macOS 原生简体拼音预编辑分词（U+2006 六分之一空格）专项优化，无需切换键盘即可命中。
  • 冲突可视化分配：当多个应用共用短缩写（如 ts 同时匹配图书与提示）时，可一键指定专属归属。
  • 零常驻、零打扰、纯离线：配置同步完成后即可退出窗口，不驻留后台、不监听键盘、不联网、不收集任何个人数据。
  • 一键无痕清理：随时可在界面内一键清空全部已生成的检索索引。

  声明：SpotPinyin 是独立的第三方效率工具，与 Apple Inc. 及任何第三方应用厂商无关。
  ```
- **技术支持网址（Support URL）**：`https://github.com/fangshuor/SpotPinYin`
- **营销网址（Marketing URL）**：`https://github.com/fangshuor/SpotPinYin`
- **隐私政策声明（App 隐私问卷选择）**：**“未收集数据（Data Not Collected）”**（应用完全离线运行，无任何网络权限或分析 SDK）。
- **审核备注（Review Notes，写给 Apple 审核员）**：
  ```text
  SpotPinyin is a 100% offline macOS utility running inside App Sandbox.
  How to test:
  1. Launch SpotPinyin. It scans installed applications in /Applications and /System/Applications in read-only mode to preview Chinese Pinyin & initial-letter search keywords.
  2. Click "核对更改…" (Review Changes) -> "保存并同步" (Save & Sync) in the bottom-right corner. This indexes the phonetic keywords into macOS Spotlight using Apple's public CoreSpotlight (CSSearchableIndex) API.
  3. Open macOS Spotlight (Command + Space) and search Pinyin keywords such as "jisuanqi" or "jsq" (Calculator / 计算器) or "rili" (Calendar / 日历). Selecting the item launches the corresponding installed app via NSWorkspace.
  4. Clicking "一键移除…" (Remove All) cleanly deletes all indexed CoreSpotlight items via CSSearchableIndex.deleteSearchableItems.
  No background daemons, no network requests, and no private APIs are used.
  ```

### English (`en-US`)
- **Name**: `SpotPinyin - Pinyin App Search`
- **Subtitle**: `Find Chinese & localized Mac apps by Pinyin`
- **Keywords**: `pinyin,chinese,launcher,search,initials,ime,shortcut,productivity,utility,mandarin`
- **Description**:
  ```text
  SpotPinyin lets bilingual Mac users find and launch installed Chinese and localized macOS applications using Pinyin, initial letters, and colloquial abbreviations — without switching keyboard layouts.

  Key Features:
  • Full Pinyin, Initials & Polyphone Accuracy: Accurately handles Mandarin polyphones (e.g., 音乐 yinyue, 银行 yinhang, 重庆 chongqing) and Traditional-to-Simplified Chinese normalization.
  • Chinese IME Pre-Edit Compatibility: Built-in syllable segmentation handles macOS Simplified Pinyin (U+2006 Six-Per-Em Space) pre-edit text automatically.
  • Alias Conflict Manager: Easily assign shared short initials (such as "ts") to your preferred app.
  • Lightweight & 100% Offline: Zero background processes after syncing, zero network access, and zero data collection.
  • One-Click Clean Removal: Remove all indexed shortcuts anytime with a single click.

  Disclaimer: SpotPinyin is an independent utility and is not affiliated with or endorsed by Apple Inc.
  ```
