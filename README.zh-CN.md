# SpotPinyin

<p align="center">
  <strong>无需切换中英文输入法，在 macOS 原生 Spotlight 中直接用拼音、首字母秒搜应用。</strong><br/>
  零常驻后台进程 · 零敏感系统权限 · 100% 纯原生 Swift 离线运行 · 支持一键无痕卸载
</p>

<p align="center">
  <a href="https://github.com/fangshuor/SpotPinYin/actions/workflows/ci.yml"><img src="https://github.com/fangshuor/SpotPinYin/actions/workflows/ci.yml/badge.svg" alt="CI Status" /></a>
  <a href="https://github.com/fangshuor/SpotPinYin/releases"><img src="https://img.shields.io/github/v/release/fangshuor/SpotPinYin?include_prereleases&label=Release" alt="Latest Release" /></a>
  <img src="https://img.shields.io/badge/macOS-13.0%2B%20(Universal)-black?logo=apple" alt="macOS 13+" />
  <img src="https://img.shields.io/badge/Swift-5.10%2B-F05138?logo=swift&logoColor=white" alt="Swift 5.10+" />
  <a href="./LICENSE"><img src="https://img.shields.io/badge/License-MIT-blue.svg" alt="MIT License" /></a>
</p>

<p align="center">
  <a href="./README.md">English Documentation</a> ·
  <a href="https://github.com/fangshuor/SpotPinYin/releases/latest">下载最新版应用</a> ·
  <a href="#命令行完整参考">命令行文档</a> ·
  <a href="#一键无痕卸载">一键卸载</a> ·
  <a href="#版权开源协议与商标声明">版权与免责声明</a>
</p>

---

## 为什么需要 SpotPinyin？

双语 Mac 用户每天按下 `⌘ + 空格` 呼出 Spotlight 启动应用时，都会高频撞上三个原生痛点：

| 真实痛点场景 | 原生 Spotlight 表现 | 使用 SpotPinyin 后直接输入 | 精准命中并启动的目标应用 |
| :--- | :--- | :--- | :--- |
| **1. 英文键盘下找中文应用** | 必须先切中文输入法打汉字 | `bilibili`、`blbl`、`bili`、`b站` | **哔哩哔哩** (`/Applications/哔哩哔哩.app`) |
| **2. 中文输入法未切换（候选框悬停）** | 候选框自动插入 `U+2006` 音节空格导致失配 | `wei xin`、`w x`、`q q`、`w p s` | **微信 / 腾讯QQ / 金山WPS** |
| **3. 英文系统或英文包名国产软件** | `WeChat`、`CapCut`、`DingTalk`、`Activity Monitor` 搜不到拼音 | `wx`、`jy` / `jianying`、`dd`、`hdjsq`、`fd`、`yscfw` | **微信 / 剪映 / 钉钉 / 活动监视器 / 访达 / 钥匙串访问** |

与其他启动器方案不同，SpotPinyin **不接管你的快捷键、不替代原生 Spotlight、不驻留任何后台进程**——同步完成后直接关闭窗口，从此由 macOS 系统索引零开销原生响应。

---

## 核心亮点

- **零常驻后台进程**：同步后即可完全退出应用，日常检索实现 **0 CPU / 0 内存常驻开销**。
- **零敏感系统权限**：不申请辅助功能（Accessibility）、键盘监听（Input Monitoring）、完全磁盘访问（Full Disk Access）或 `sudo` 权限。
- **绝不触碰原始应用**：不修改原应用的 `Info.plist`、扩展属性或代码签名，100% 不影响应用自动更新与 Gatekeeper 安全校验。
- **独家中文输入法候选框预编辑（`U+2006`）兼容**：内置普通话音节分词引擎，针对 macOS 原生简体拼音（`SCIM.ITABC`）候选框悬停时的 `U+2006`（六分之一空格）及鼻音连读歧义边界（如 `fang an` vs `fan gan`、`xian yu` vs `xi an yu`）自动注入双分词检索词。
- **主流中文 Mac 应用开箱 100% 覆盖**：
  - 自动解析现代 macOS `InfoPlist.loctable`、简繁体 `.lproj/InfoPlist.strings` 与 Cryptex 系统应用（包含 **Safari浏览器、访达、钥匙串访问、应用商店、活动监视器、系统设置** 等）。
  - 内置 **80+ 款主流国产 Mac 应用**词典与英文包名智能兜底（即使 `WeChat.app`、`QQ.app`、`WPS Office.app`、`CapCut.app`、`DingTalk.app`、`Feishu.app`、`NeteaseMusic.app`、`BaiduNetdisk_mac.app`、`aDrive.app`、`Nutstore.app`、`ToDesk.app`、`Bob.app` 等采用英文包名且未本地化标题，也能开箱即搜全拼、首字母与常用简称），同时**绝不污染** `Xcode`、`Chrome`、`Cursor` 等纯英文国际软件。
  - **精准多音字与繁简归一**：精准处理 `音乐 (yue)`、`银行/行情 (hang)`、`重庆/重命名 (chong)`、`长桥/长沙 (chang)`、`调度 (diao)`、`便笺 (bian)`、`番茄 (qie)`、`薄荷 (bo)`、`弹唱/弹窗 (tan)`、`拓词 (tuo)`、`旅行 (lv/lu 双向匹配)` 及 `網易雲音樂 → wangyiyunyinyue / wyy`。
- **原生 SwiftUI 管理应用 + 全功能 CLI 双栖共享**：图形界面与命令行共用同一套配置与安全锁，支持实时验证本机 Spotlight 命中状态、缩写冲突分配、多步撤销以及**底栏一键无痕移除**。

---

## 快速安装与使用

支持 **macOS 13 Ventura 及更高版本**（Apple Silicon `arm64` + Intel `x86_64` 原生通用二进制）。

### 方式一：图形界面应用（推荐大多数用户）

1. 前往 [GitHub Releases](https://github.com/fangshuor/SpotPinYin/releases/latest) 下载 **`SpotPinyin-macos-universal.zip`** 并解压，将 `SpotPinyin.app` 拖入 `/Applications`（应用程序）目录打开。
   > *提示：若首次打开未公证构建时系统提示无法验证开发者，可在访达中按住 `Control` 右键点击 `SpotPinyin.app` 选择“打开”，或使用下方源码一键编译。*
2. 打开窗口后仅做只读预览，不会自动改动磁盘：
   - **左侧边栏**：可按“已选 / 全部 / 冲突”筛选，支持用 `⌘F` 搜索应用名、全拼或首字母；切到“全部”可为任意纯英文应用（如 `Chrome`、`Cursor`）开启中文输入法分词支持或添加中文简称。
   - **右侧详情页**：可点击任意推荐搜索词**实时查询本机 Spotlight 索引是否命中**；遇到多个应用共用缩写（如 `ts` 同时匹配“图书”与“提示”），可一键点击“只分配给此应用”。
3. 点击右下角 **“核对更改…”**（或按 `⌘S`），检查新增、更新与移除明细后点击 **“保存并同步”**。
4. 同步完成后即可退出 `SpotPinyin.app`。按下 `⌘ + 空格`，直接输入 `wx`、`blbl`、`wyy`、`jy`、`fd`、`hdjsq` 体验秒开！

### 方式二：命令行工具（CLI）安装

从 [GitHub Releases](https://github.com/fangshuor/SpotPinYin/releases/latest) 下载 `spotpinyin-macos-universal.tar.gz` 与对应的 `.sha256` 校验文件：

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

### 方式三：从源码本地编译（零第三方依赖）

确保已安装 Xcode 或 Command Line Tools（Swift 5.10+）：

```bash
git clone https://github.com/fangshuor/SpotPinYin.git
cd SpotPinYin

# 1. 编译并打包原生管理界面 SpotPinyin.app
swift build -c release
stage="$(mktemp -d)"
./scripts/bundle-manager.sh "$(swift build -c release --show-bin-path)" "$stage/SpotPinyin.app" 0.2.0
open "$stage"

# 2. 或直接运行 CLI 同步与体检
"$(swift build -c release --show-bin-path)/spotpinyin" sync
"$(swift build -c release --show-bin-path)/spotpinyin" doctor --verify-all
```

---

## 技术原理与安全架构

```mermaid
flowchart LR
    A["AppScanner<br/>只读扫描已安装应用 & Cryptex"] --> B["Localization & BuiltinDictionary<br/>loctable / strings / 80+ 国产包名兜底"]
    B --> C["PinyinEngine + ChineseIMESegmenter<br/>多音字词典 · 繁简归一 · U+2006 候选框分词"]
    C --> D{"运行环境自动路由"}
    D -->|"直装版 / CLI"| E["~/Applications/SpotPinyin/*.app<br/>轻量 LSUIElement 代理包 · 原子替换"]
    D -->|"App Store 沙盒版"| F["CoreSpotlight (CSSearchableIndex)<br/>容器内安全索引 · NSUserActivity 唤醒"]
    E --> G["macOS 原生 Spotlight 索引<br/>零后台常驻秒搜启动"]
    F --> G
```

### 多层文件安全保护机制（直装版 & CLI）

1. **输出目录禁区守卫**：严禁将 `/`、`/Applications`、`~/Applications` 根目录、`~/Desktop`、`~/Documents`、系统目录或符号链接设为输出目录，默认仅写入专用子目录 `~/Applications/SpotPinyin/`。
2. **双重托管身份校验**：覆盖或删除任何 `.app` 前，强制同时校验 `SpotPinyinManaged == true` 与 `io.github.spotpinyin.proxy.*` 标识符前缀——**即使传入 `--force` 也绝不覆盖或删除任何真实用户应用与符号链接**。
3. **临时构建 + 签名预检 + 原子替换**：所有代理包先在隐藏临时目录构建并通过 `codesign --verify --deep --strict` 校验，再调用 `FileManager.replaceItemAt` 原子替换，最后才清理过期旧包；任一环节出错，原有快捷方式均完好无损。
4. **智能防重复命名（`--naming auto`）**：
   - 原应用在当前系统已按中文索引（如 `哔哩哔哩.app`）时，代理包自动命名为 `Bilibili.app` 并剔除重复中文原名；
   - 原应用在英文系统按英文索引（如 `WeChat.app`、`Activity Monitor.app`）时，代理包自动命名为 `微信.app`、`活动监视器.app` 并剔除重复英文原名。
5. **极小磁盘占用**：每个通用架构代理包（含本机实时提取的高清 `.icns` 图标与代码签名）平均仅 **~195 KB**，80 个应用合计仅约 15 MB。

---

## 一键无痕卸载

SpotPinyin 在设计之初就保证了**随时可一键干净移除，绝不给系统留垃圾**：

- **图形界面一键移除**：打开 `SpotPinyin.app`，直接点击底栏的 **“一键移除…”**（或顶栏菜单 `文件 → 移除所有快捷方式…`）：
  - 默认模式：毫秒级移除全部生成的快捷方式并自动向 macOS LaunchServices 注销记录，删除空的 `~/Applications/SpotPinyin` 目录，保留个人自定义别名方便日后恢复；
  - 勾选 **“同时清除个人设置与自定义别名（彻底卸载无残留）”**：一并清理 `~/.config/spotpinyin` 配置文件与状态目录，随后将 `SpotPinyin.app` 拖入废纸篓即可实现 **100% 零文件残留卸载**。
- **命令行一键移除**：
  ```bash
  spotpinyin uninstall --dry-run   # 安全预览将移除的托管快捷方式
  spotpinyin uninstall             # 移除全部快捷方式，保留个人设置
  spotpinyin uninstall --purge     # 彻底移除全部快捷方式及 ~/.config/spotpinyin 配置
  ```

---

## 命令行完整参考

```bash
# 1. 扫描预览本机可建立拼音索引的应用（默认支持深入 2 层子目录，如 /Applications/JetBrains/*.app）
spotpinyin scan
spotpinyin scan --no-system
spotpinyin scan --json

# 2. 生成或增量同步拼音快捷方式
spotpinyin sync
spotpinyin sync --dry-run

# 3. 持久化全局配置管理
spotpinyin config show
spotpinyin config set system-apps true
spotpinyin config set naming auto          # auto | pinyin | chinese
spotpinyin config set scan-depth 2         # 0..5

# 4. 按需为高频纯英文应用开启中文输入法候选框（U+2006）直搜桥接
spotpinyin ime enable "Google Chrome" Cursor
spotpinyin ime disable Telegram
spotpinyin ime list

# 5. 短缩写冲突专属归属（如将 'ts' 专属分配给 图书）
spotpinyin prefer ts 图书
spotpinyin prefer --list
spotpinyin prefer --clear ts

# 6. 为任意应用添加或移除自定义别名 / 中文简称
spotpinyin add "哔哩哔哩" bili b站
spotpinyin add "Visual Studio Code" vscode 代码编辑器
spotpinyin remove "Visual Studio Code" 代码编辑器
spotpinyin exclude "国际象棋"
spotpinyin include "国际象棋"

# 7. 全量真机 Spotlight 索引命中与代码签名体检
spotpinyin doctor --verify-all
spotpinyin doctor --verify wx

# 8. 测试任意词条的拼音、多音字、混排缩写与中文输入法分词结果
spotpinyin pinyin "网易云音乐"
spotpinyin pinyin "携程旅行"

# 9. 清理已卸载应用的失效孤儿代理 / 完整卸载
spotpinyin clean
spotpinyin uninstall --purge
```

---

## 常见问题（FAQ）

<details>
<summary><strong>1. 中文输入法候选框悬停时，为什么有时需要按两下回车（Return）？</strong></summary>
<p>当中文输入法候选框处于未上屏（Marked Text）状态时，macOS 文本输入系统会使用第一下 <code>Return</code> 将原始英文字母确认到 Spotlight 搜索框，第二下 <code>Return</code> 由 Spotlight 启动目标应用。这是 macOS 输入法框架的原生机制；若在英文输入状态下输入拼音或首字母，则只需按一下回车即可直接启动。</p>
</details>

<details>
<summary><strong>2. Spotlight 搜索结果的排名顺序是由谁决定的？</strong></summary>
<p>SpotPinyin 负责为应用注册精准的检索词（并支持通过“冲突分配”消除自身生成的重复短缩写），而 Spotlight 列表最终的先后排名由 macOS 系统根据你的历史点击频率动态学习决定。对某个缩写（如 <code>wx</code>）点选启动 1～2 次后，macOS 会自动将其固定在 Top Hit 首位。</p>
</details>

<details>
<summary><strong>3. 新安装、更新或卸载了某个应用后需要重新运行吗？</strong></summary>
<p>原有已同步的应用在日常版本更新后无需任何操作（路径不变或 Bundle ID 不变均可正常启动）。当你新安装了中文应用或卸载了旧应用时，重新打开一次 <code>SpotPinyin.app</code> 点“保存并同步”（或执行 <code>spotpinyin sync</code> / <code>spotpinyin clean</code>）即可。</p>
</details>

---

## 自动化测试与发布构建

仓库内置 **164 个 XCTest 自动化回归测试**，全面覆盖多音字词典遮蔽自检、繁简转换、`U+2006` 输入法音节切分、Cryptex/CoreServices 系统扫描、防覆盖与符号链接安全边界、损坏 Manifest 保护、多目录隔离、`flock` 并发锁、`CoreSpotlight` 沙盒后端以及真实 `SpotPinyinLauncher` 启动器执行：

```bash
# 运行完整测试套件
swift test

# 构建通用双架构发布包（dist/SpotPinyin.app、ZIP、CLI Tarball 及 SHA256）
./scripts/package-release.sh v0.2.0

# 使用本机 Apple Developer ID 证书自动签名与公证（可选）
./scripts/sign-and-notarize.sh v0.2.0

# 构建符合 Mac App Store 沙盒规范的上架安装包（dist-mas/）
./scripts/build-mas-pkg.sh v0.2.0
```

---

## 版权、开源协议与商标声明

- **开源协议**：本项目基于 [MIT License](./LICENSE) 开源，Copyright © 2026 Enze Liu (`fangshuor`) and SpotPinyin Contributors。
- **隐私与零资产重分发保证**：
  - 本项目 **100% 离线运行**，无任何网络请求、遥测分析或个人数据收集（详见内置 [PrivacyInfo.xcprivacy](./Resources/PrivacyInfo.xcprivacy) 隐私清单）。
  - 本代码仓库及预编译安装包中**不包含、不存储、不分发任何第三方应用图标或专有受版权保护资产**；所有应用图标均仅在用户本机同步时由系统 API 从用户已合法安装的本地应用中实时读取供本机显示。
- **商标与独立性声明（Trademark Notice）**：
  - `Apple`、`macOS`、`Spotlight`、`Finder`（访达）、`Safari`、`App Store` 及 `Keychain` 是 Apple Inc. 在美国及其他国家和地区的注册商标。
  - 代码内置汉语拼音词典中所引用的第三方软件名称与 `CFBundleIdentifier` 标识符均归其各自商标持有人所有，在此仅基于本地操作系统检索互操作性（Interoperability）及指示性合理使用（Nominative Fair Use）原则用于注音映射。
  - **SpotPinyin 是独立的第三方开源工具，与 Apple Inc. 或任何第三方应用开发商均无隶属、合作、授权或背书关系。**
