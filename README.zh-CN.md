# SpotPinyin

[English Documentation](./README.md)

**为 macOS 原生 Spotlight 添加中文应用全拼、首字母、前缀及自定义别名搜索支持。**  
无需常驻后台 · 无需替换启动器 · 无需辅助功能权限 · 绝不修改原始应用包与代码签名。

---

## 为什么需要 SpotPinyin？

在 macOS（尤其是英文系统环境 `en_US`，已于 macOS 27.2.1 实测验证）上使用中文应用时，原生 Spotlight（`⌘ + Space` 全局搜索与 `⌘ + Space → ⌘ + 1` 应用搜索）存在两大长期痛点：

1. **中文应用无法通过拼音或首字母搜索**：明明已安装 `哔哩哔哩.app`、`抖音.app`，在不切换中文输入法时输入 `bilibili`、`blbl`、`bili`、`douyin`、`dy`，Spotlight 只会提示去 App Store 搜索。
2. **英文系统下双语应用与系统工具无法用中文/拼音搜索**：在 `en_US` 系统中，`WeChat.app` 仅被 Spotlight 索引为 `"WeChat"`——不仅输入 `weixin` / `wx` 搜不到，**甚至直接输入中文 `"微信"` 也搜不到**；系统自带的 `Activity Monitor`（活动监视器）、`Disk Utility`（磁盘工具）、`System Settings`（系统设置）同样无法通过 `huodongjianshiqi` / `hdjsq` 打开。

**SpotPinyin** 采用零第三方依赖的原生 Swift 实现，在不改动任何原始应用的前提下，让原生 Spotlight 原地支持中文全拼、首字母、双字/三字前缀、多音字自动纠正、自定义别名与英文系统下的中文系统应用搜索。

---

## 核心技术亮点

1. **轻量级原生代理 `.app` + `CFBundleAlternateNames`**
   - 在 `~/Applications/SpotPinyin/` 下自动生成约 50 KB 的原生 Mach-O 代理 `.app` 并完成本地 Ad-hoc 签名（`codesign -s -`），无需用户安装 Xcode 也可直接运行二进制发布包。
   - 利用 Apple 官方 `CFBundleAlternateNames` 元数据机制注入全拼、首字母、音节前缀及自定义别名，同时完美支持 `⌘ + Space` 全局搜索与 `⌘ + 1` 应用专用搜索。
2. **零重复搜索结果的智能命名策略（`--naming auto`）**
   - 直接通过 CoreServices 读取目标应用当前在 Spotlight 中的真实索引名 `kMDItemDisplayName`：
     - 若原应用已按中文索引（如 `哔哩哔哩.app`），代理应用自动命名为 `Bilibili.app` 且不在别名中重复写入 `"哔哩哔哩"`——**搜中文只出原应用，搜拼音只出代理入口，绝不双影重复**。
     - 若原应用按英文索引（如英文系统下的 `WeChat.app`、`Activity Monitor.app`），代理应用自动命名为 `微信.app`、`活动监视器.app`——**搜英文只出原应用，搜中文或拼音只出代理入口**。
3. **无感转发启动与窗口唤醒（`LSUIElement = true` + `kAEReopenApplication`）**
   - 代理应用声明 `LSUIElement = true`，从 Spotlight 回车启动时**绝不会在 Dock 栏产生额外图标跳动或菜单栏闪烁**。
   - 优先按 `CFBundleIdentifier` 动态定位原应用（即使原应用更新或移动位置依然有效），并通过 `NSWorkspace.openApplication` 发送标准 `rapp` 事件——原应用未运行时直接启动；已运行但关闭了主窗口（如微信/哔哩哔哩驻留后台）时自动重新唤出主窗口，随后在 `<20 ms` 内自动退出。
4. **双格式本地化读取（`InfoPlist.loctable` + `.lproj/InfoPlist.strings`）**
   - 同时支持第三方应用的 `zh-Hans.lproj/InfoPlist.strings` 与现代 macOS 系统应用的二进制编译表 `InfoPlist.loctable`，完整解锁英文 macOS 下的中文系统应用拼音搜索。
5. **四层多音字与混合词条拼音引擎**
   - 内置 75+ 款主流中文 Mac 应用词典 + 120+ 条上下文词组级多音字规则（自动修正 `网易云音乐 → wangyiyunyinyue`、`重庆银行 → chongqingyinhang`、`高德地图 → gaodeditu`、`调度中心 → diaoduzhongxin`、`便笺 → bianjian / bianqian`），并支持 `ü → v` 键盘输入变体（如 `绿洲` 同时支持 `lvzhou` 与 `luzhou`）及中英混排提取（如 `iPhone镜像` 同时支持 `iphonejingxiang` 与 `jingxiang` / `jx`）。
6. **中文输入法候选框预编辑分词空格容错（`U+2006` Six-Per-Em Space）**
   - 在 macOS 原生简体拼音（`SCIM.ITABC`）未切换英文、候选框悬停时，输入法会在音节间自动插入 `U+2006`（六分之一空格，如 `bi li bi li`、`b l b l`、`sa fa ri`、`ch r o me`），导致原生 Spotlight 失配。
   - SpotPinyin 内置 [ChineseIMESegmenter.swift](./Sources/SpotPinyinCore/ChineseIMESegmenter.swift) 模拟中文输入法最大正向音节切分及输入中途前缀态，自动注入 `U+0020` 与 `U+2006` 双编码别名；还可通过 `spotpinyin sync --english-ime` 为纯英文应用（如 `Chrome`、`Cursor`、`Telegram`）一键开启中文输入法直搜兼容。

---

## 安装与构建

### 从源码编译（零第三方依赖）

环境要求：macOS 13+，Swift 5.10+：

```bash
git clone https://github.com/kevin/spotpinyin.git
cd spotpinyin
swift build -c release --arch arm64 --arch x86_64
```

---

## 常用命令

```bash
# 1. 扫描本机应用并预览将生成的拼音、首字母与别名
spotpinyin scan

# 2. 仅扫描用户安装的应用（排除 /System/Applications 系统自带应用）
spotpinyin scan --no-system

# 3. 生成或增量更新 Spotlight 拼音搜索入口（二次同步仅需百毫秒级）
spotpinyin sync

# 4. 为任意应用添加自定义别名（支持应用名或 Bundle ID，中英文应用均可）
spotpinyin add "哔哩哔哩" bili b站
spotpinyin add CapCut jianying jy 剪映

# 5. 排除不需要生成拼音代理的应用
spotpinyin exclude com.apple.Chess

# 6. 查看当前已激活的代理入口列表
spotpinyin list

# 7. 诊断 Spotlight 索引状态、代码签名、失效入口并执行实机 mdfind 校验
spotpinyin doctor --verify bilibili

# 8. 清理已卸载原应用遗留的代理入口
spotpinyin clean

# 9. 一键卸载所有由 SpotPinyin 创建的代理入口，100% 恢复系统初始状态
spotpinyin uninstall
```

---

## 配置文件说明

用户配置与状态清单默认保存在 `~/.config/spotpinyin/`：
- `config.json`：保存自定义别名、排除列表、是否包含系统应用（`includeSystemApps`）及代理命名风格（`namingStyle`）。
- `manifest.json`：记录所有由 SpotPinyin 托管的代理 `.app` 指纹与路径，确保增量更新和 `clean` / `uninstall` 安全精准，绝不误删用户自己的应用。

---

## 开源许可

本项目基于 [MIT License](./LICENSE) 开源。应用图标均在用户本机同步时从已安装应用实时提取，仓库不包含任何第三方厂商图标资产。
