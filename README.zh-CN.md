# SpotPinyin

[English Documentation](./README.md)

> **无需切换输入法，在 macOS 原生 Spotlight 中直接用拼音搜索应用。**  
> 无常驻后台进程 · 无额外敏感权限 · 原生 Spotlight 体验。

---

## 三大核心体验场景

完成一次 `spotpinyin sync` 后，直接按下 `⌘ + Space`（或 `⌘ + Space → ⌘ + 1` 应用搜索）即可体验：

| 真实痛点场景 | Spotlight 直接输入 | 命中并启动的目标应用 |
| :--- | :--- | :--- |
| **1. 英文键盘下直搜中文应用** | `bilibili`、`blbl`、`bili`、`b站` | **哔哩哔哩** (`/Applications/哔哩哔哩.app`) |
| **2. 中文输入法未切换（候选框悬停）** | `wei xin`、`w x`、`w e cha t`（连按两下回车） | **微信 / WeChat** (`/Applications/WeChat.app`) |
| **3. 英文 macOS 系统搜系统工具** | `hdjsq`、`huodongjianshiqi` | **活动监视器 / Activity Monitor** |

> *开源仓库展示建议*：正式发布到 GitHub 时，可将上述三个场景各录制一段 5 秒 GIF 动图置于此处，用户一眼即可看懂项目价值。

---

## 长期设计原则

- **零常驻后台进程**：仅在执行命令时运行，同步完成后不占用任何后台内存或 CPU。
- **零敏感系统权限**：不申请辅助功能（Accessibility）、键盘监听、完全磁盘访问或 `sudo` 权限。
- **不修改原始应用包**：绝不改动原应用的 `Info.plist`、扩展属性或代码签名，不影响应用自动更新与 Gatekeeper 校验。
- **零第三方依赖**：100% 纯原生 Swift 编写，仅调用 macOS 系统框架（`Foundation`、`AppKit`、`CoreServices`、`ImageIO`）。
- **完全离线运行**：无任何网络请求。

---

## 核心特色：中文输入法候选框预编辑（`U+2006`）兼容

普通拼音脚本只生成连续无空格的 `bilibili` / `blbl`。  
但中文用户的真实高频痛点是：**当前正处于中文拼音输入法（如 macOS 原生简体拼音 `SCIM.ITABC`），呼出 Spotlight 直接敲字母时，候选框会在输入框内自动插入 `U+2006`（六分之一空格 Six-Per-Em Space）进行音节切分**：

| 键盘敲击 | 候选框未提交时的输入框实际内容 (`U+2006`) | 原生 Spotlight | 使用 SpotPinyin 后 |
| :--- | :--- | :---: | :---: |
| `bilibili` | `bi li bi li` | 无应用结果 | 命中 **哔哩哔哩** |
| `blbl` | `b l b l` | 无应用结果 | 命中 **哔哩哔哩** |
| `weixin` | `wei xin` | 无应用结果 | 命中 **微信 (WeChat)** |
| `Chrome`（按需开启 `ime enable`） | `ch r o me` / `ch ro` | 无应用结果 | 命中 **Google Chrome** |
| `Cursor`（按需开启 `ime enable`） | `cu r so r` | 无应用结果 | 命中 **Cursor** |

SpotPinyin 内置 [ChineseIMESegmenter.swift](./Sources/SpotPinyinCore/ChineseIMESegmenter.swift)，完整建模普通话 413 音节表、前后鼻音/元音连读歧义边界（如 `fang an` vs `fan gan`、`xian yu` vs `xi an yu`）以及输入中途的未完成音节前缀态，同时注入 `U+0020` 与 `U+2006` 两种分词别名。  
*（交互提示：候选框悬停时，macOS 输入法框架会使用第一下 `Return` 确认英文字母上屏，第二下 `Return` 由 Spotlight 启动应用——无需切换输入法，连敲两下回车即可。）*

---

## 技术实现与安全保护机制

SpotPinyin 在 `~/Applications/SpotPinyin/` 下生成轻量级 `LSUIElement` 原生代理 `.app` 并通过 `CFBundleAlternateNames` 向 Spotlight 注册检索词：

- **真实体积占用**：通用架构 `SpotPinyinLauncher` 可执行文件约 110 KB（单架构约 55 KB）；包含从本机提取的高清 `.icns` 图标与代码签名后，每个完整代理 `.app` 平均约 **195 KB**（实测 63 个应用总计约 12 MB）。
- **精准寻址与窗口唤醒**：启动器优先校验并打开同步时记录的 `SpotPinyinTargetPath`（避免本机存在多个同 Bundle ID 副本时开错版本），原应用移动位置后自动通过 `NSWorkspace` 按 Bundle ID 兜底定位；通过 `NSWorkspace.openApplication` 自动派发 `kAEReopenApplication` (`rapp`) 事件，支持唤醒已关闭主窗口的后台运行应用，Apple Silicon 实测进程调度耗时约 **35–90 ms**，并具备超时错误码与卸载提示保护。
- **智能减少重复搜索结果（`--naming auto`）**：
  - 原应用在当前系统语言下已按中文索引（如 `哔哩哔哩.app`）时，代理包命名为 `Bilibili.app` 且不在别名中重复包含 `"哔哩哔哩"`。
  - 原应用在英文系统下按英文索引（如 `WeChat.app`、`Activity Monitor.app`）时，代理包命名为中文 `微信.app`、`活动监视器.app` 且剔除英文原名。
  - 若为纯英文应用开启输入法桥接（`spotpinyin ime enable Chrome`），生成的代理包与原应用同名，在英文搜索下可能出现两个同名入口；因此全局 `english-ime` 默认保持关闭，推荐仅对高频英文应用按需开启。
- **多层文件操作安全**：
  - 禁止将 `/Applications`、`~/Applications` 根目录、`~/Desktop`、系统目录或符号链接设为输出目录。
  - 覆盖或删除任何 `.app` 前强制双重校验 `SpotPinyinManaged == true` 与 `io.github.spotpinyin.proxy.*` 前缀（即便传入 `--force` 也绝不覆盖用户真实应用或符号链接）。
  - 采用临时目录构建 + 签名校验通过后再执行原子替换（`FileManager.replaceItemAt`）+ 最后清理过期代理的顺序；若 Launcher 缺失或签名失败，原有代理包保持完好。
  - 按输出目录隔离独立 Manifest 与 `flock` 进程锁，所有写入/删除命令统一支持严格的 `--dry-run` 预览与未知参数拦截。
- **繁体中文、混合词条与词典自检**：
  - 支持 `InfoPlist.loctable` 与 `.lproj/InfoPlist.strings`（含简体与繁体中文回退），内置 `Traditional-Simplified` 自动归一（如 `網易雲音樂 → wangyiyunyinyue / wyy / wyymusic`）、中英混排部分拼音缩写（如 `iPhone镜像 → iphonejx`）及自动化词典完整性校验（`DictionaryValidator`）。

---

## 安装方式

已在 **macOS 27.2.1 (Build 26B131)** 实机验证，兼容 **macOS 13.0+**（Apple Silicon `arm64` 与 Intel `x86_64` 通用二进制）。

### 方式一：Homebrew 安装

```bash
brew install --formula ./Formula/spotpinyin.rb
spotpinyin sync
```

### 方式二：GitHub Release 预编译通用二进制

从 Releases 下载 `spotpinyin-macos-universal.tar.gz`：

```bash
tar -xzf spotpinyin-macos-universal.tar.gz
# 说明：在配置 Apple Developer ID 公证前，预编译包采用本地 Ad-hoc 签名；
# 若浏览器下载后触发 macOS Gatekeeper 隔离提示，请先移除 quarantine 属性：
xattr -dr com.apple.quarantine bin/spotpinyin libexec/SpotPinyinLauncher

mkdir -p ~/.local/bin ~/.local/libexec
cp bin/spotpinyin ~/.local/bin/spotpinyin
cp libexec/SpotPinyinLauncher ~/.local/libexec/SpotPinyinLauncher
spotpinyin sync
```

### 方式三：从源码构建

环境要求：Swift 5.10+（Xcode 或 Command Line Tools）：

```bash
git clone https://github.com/kevin/spotpinyin.git
cd spotpinyin
swift build -c release
BIN_DIR="$(swift build -c release --show-bin-path)"
"$BIN_DIR/spotpinyin" sync
```

---

## 常用命令参考

```bash
# 1. 扫描预览（默认支持最多深入 2 层子目录，如 /Applications/JetBrains/*.app）
spotpinyin scan
spotpinyin scan --no-system

# 2. 生成或增量更新 Spotlight 拼音代理
spotpinyin sync

# 3. 持久化配置管理（避免一次性参数在后续 add/sync 时被重置）
spotpinyin config show
spotpinyin config set system-apps false
spotpinyin config set naming auto
spotpinyin config set scan-depth 2

# 4. 按需为指定纯英文应用开启中文输入法候选框直搜桥接
spotpinyin ime enable "Google Chrome" Cursor
spotpinyin ime disable Telegram
spotpinyin ime list

# 5. 自定义短别名/首字母冲突归属（如将 'ts' 专属分配给 图书，注意：仅控制 SpotPinyin 生成的别名，不改变 Spotlight 内部排序算法）
spotpinyin prefer ts 图书
spotpinyin prefer --list

# 6. 添加或移除自定义别名
spotpinyin add "哔哩哔哩" bili b站
spotpinyin add CapCut jianying jy 剪映
spotpinyin remove CapCut jy

# 7. 安全预览任意变更命令（--dry-run 不产生任何文件写入或删除）
spotpinyin uninstall --dry-run
spotpinyin add "抖音" tiktok --dry-run

# 8. 全量 Spotlight 真实索引验收（逐个校验全拼、首字母、U+2006 输入法分词及代码签名）
spotpinyin doctor --verify-all

# 9. 清理已卸载应用的失效代理 / 卸载移除所有托管代理
spotpinyin clean
spotpinyin uninstall          # 移除生成的托管代理，保留 ~/.config/spotpinyin 用户配置
spotpinyin uninstall --purge  # 同时移除代理与配置目录
```

---

## 自动化测试与发布打包

项目包含 **137 个 XCTest 自动化回归测试用例**，完整覆盖多音字与繁体转换、词典规则遮蔽自检、中文输入法 `U+2006` 分词、有限深度递归扫描、防覆盖与符号链接安全、损坏 Manifest 保护、多目录隔离、`flock` 并发锁、CLI 严格参数校验以及真实 `SpotPinyinLauncher` 启动器执行：

```bash
swift test
./scripts/package-release.sh v0.2.0
```

---

## 开源许可

基于 [MIT License](./LICENSE) 开源。应用图标均在用户本机同步时实时提取，本仓库不包含或分发任何第三方应用图标资产。
