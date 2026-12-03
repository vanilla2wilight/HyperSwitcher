<div align="center">
  <img src="docs/assets/icon.png" width="128" alt="Qord Icon" />
  <h1>Qord</h1>
  <p><strong>零驱动、轻量级原生 macOS Caps Lock → Hyper 键 (<code>⌃⌥⇧⌘</code>)、单键应用秒切与双应用工作区分屏工具</strong></p>

  <p>
    <img src="https://img.shields.io/badge/macOS-14.0%2B-0A84FF?style=flat-square&logo=apple&logoColor=white" alt="macOS 14.0+" />
    <img src="https://img.shields.io/badge/Arch-Universal%20(Apple%20Silicon%20%26%20Intel)-5E5CE6?style=flat-square" alt="Universal Binary" />
    <img src="https://img.shields.io/badge/Swift-6-F05138?style=flat-square&logo=swift&logoColor=white" alt="Swift 6" />
    <img src="https://img.shields.io/badge/License-MIT-34C759?style=flat-square" alt="License: MIT" />
  </p>

  <p>
    <strong>简体中文</strong> · <a href="README_EN.md">English</a>
  </p>
</div>

---

**Qord**（取自 **Q**uad + Ch**ord**）是一款纯原生 Swift / AppKit / SwiftUI 编写的轻量级 macOS 工具，利用系统自带的 **`hidutil` + `CGEventTap`** 实现 **Caps Lock → Hyper 键 (`⌃⌥⇧⌘` / `left_shift + left_control + left_option + left_command`)** 映射，并结合类似 Raycast 的 **单键三态应用秒切**、**双应用工作区分屏** 与 **四层实时快捷键冲突检测**——无需安装任何内核扩展、DriverKit 驱动或 `root` 后台守护进程。

https://github.com/user-attachments/assets/b0fb6272-9427-4a90-8908-e0407aec04c9

<p align="center">
  <sub>🎬 中文宣传片（播放时请点击右上角开启声音）</sub>
</p>

---

## 免费下载与安装 (Download & Install)

### 1. 下载 DMG 安装包

👉 **[前往 GitHub Releases 免费下载最新 DMG 安装包](../../releases/latest)**

下载 `Qord-v1.3.0-macOS-universal.dmg`（同时支持 Apple Silicon M 系列与 Intel Mac），可选校验 `SHA256SUMS.txt`：

```bash
shasum -a 256 -c SHA256SUMS.txt
```

### 2. 拖拽安装

1. 双击打开 `Qord-v1.3.0-macOS-universal.dmg`。
2. 将 **`Qord.app`** 拖拽至右侧 **`Applications`** 文件夹替身，随后推出磁盘镜像。

### 3. 首次打开未公证开源应用的 Gatekeeper 放行说明

由于个人开源项目未使用付费 Apple Developer 证书进行公证（Notarization），首次从「应用程序」启动时 macOS Gatekeeper 可能会拦截提示。可通过以下任一方式放行：

- **图形界面方式**：尝试打开一次后，打开 **系统设置 → 隐私与安全**，滚动至底部安全性区域，点击 **「仍要打开」** 并输入密码确认。
- **终端一行放行（移除下载隔离属性）**：
  ```bash
  xattr -cr /Applications/Qord.app
  ```

### 4. 一次性「设备控制和数据访问」授权（旧版 macOS 为「辅助功能」）

Qord **纯本地运行**，拦截全局按键事件需要一次性开启 macOS **设备控制和数据访问**（macOS 26 及更早版本显示为 **辅助功能**）权限：

1. 启动后若顶部出现橙色提示横幅，点击 **「前往系统设置授权」**（或前往 **系统设置 → 隐私与安全 → 设备控制和数据访问**；macOS 26 及更早版本为 **辅助功能**）。
2. 在列表中打开 **`Qord`** 开关（macOS 27+ 环境下如遇到 **System & App Protection Override** 安全确认提示，按系统弹窗引导允许即可）。
3. 返回应用点击 **「重新检测」**，状态胶囊变为绿色 **`● 已就绪`** 且横幅自动收起即可使用。

---

## 为什么选择 Qord？（对比 Karabiner-Elements）

如果你只需要把 Caps Lock 变成顺手的 Hyper 键并一键直达常用应用，Qord 提供更克制、透明且低侵入的原生方案：

| 对比维度 | Qord | Karabiner-Elements |
| :--- | :--- | :--- |
| **底层实现** | 系统原生 `hidutil` + `CGEventTap` | 安装 DriverKit 虚拟 HID 设备驱动 |
| **权限模型** | 仅需普通用户「设备控制和数据访问」（旧版称「辅助功能」）权限，**无需 `root`** | 需要系统扩展授权与 `root` 后台守护进程 |
| **应用三态秒切** | **开箱即用**：启动 / 隐藏 / 置顶切换（支持单应用、双应用工作区分屏及访达自定义目录） | 需手动编写复杂 JSON 规则或脚本 |
| **冲突检测** | 内置四层实时冲突检测（系统热键/应用菜单/规则重复） | 无内置可视化冲突检测 |
| **代码体量与审计** | 纯 Swift 开源代码，无网络请求，易于自行编译审查 | 庞大 C++ 驱动与多进程架构 |
| **退出还原** | 退出或收到 `SIGINT`/`SIGTERM` 自动清理映射 | 依赖守护进程维持虚拟键盘状态 |

---

## 核心功能亮点

### 1. Caps Lock → Hyper 键 (`⌃⌥⇧⌘`) 与动态状态栏图标

- 通过 `/usr/bin/hidutil` 将物理 Caps Lock (`0x700000039`) 映射为 `F18` (`0x70000006D`)，再由 `CGEventTap` 实时合成为默认四键左修饰键组合 `left_shift + left_control + left_option + left_command`（`⌃⌥⇧⌘`，同时完整保留物理按下的右侧修饰键）。
- **自定义 3–4 键 Hyper 组合**：在主卡片中点击 `⇧ Shift` / `⌃ Ctrl` / `⌥ Opt` / `⌘ Cmd` 键帽即可自由开关对应左修饰键（至少保留 3 个修饰键，右侧「还原默认」一键恢复四键默认组合）。
- 主界面提供物理雕塑感键帽 (`SculptedKeycapView`) 实时按压动效；顶部菜单栏图标 (`MenuBarIconRenderer`) 与主图标保持 1:1 视觉同源，实时反馈 **就绪 / 按下激活 / 已关闭** 三种状态：

<div align="center">
  <img src="docs/assets/menubar-states.png" width="360" alt="Qord Menu Bar Icon States (Ready, Active, Disabled)" />
</div>

### 2. 三态单键应用秒切与双应用「工作区」分屏 (`AppSwitcher` & `WindowTiler`)

- **单应用三态切换**：预置示范规则 **`⌥ + S` → Safari**。按下绑定的快捷键时自动判断目标应用状态：
  1. **未运行**：启动应用并置于前台。
  2. **已运行且当前处于最前台并可见**：自动隐藏 (`hide`) 应用。
  3. **在后台或已隐藏**：取消隐藏并激活所有窗口置顶。
- **双应用「工作区」分屏切换 (`Workspace Split-Screen`)**：在统一的规则编辑器中可选择 **1 个应用（单切）** 或 **2 个应用（组成工作区分屏）**：
  - **灵活排版与比例**：支持 **左右分屏 (`Left / Right`)** 与 **上下分屏 (`Top / Bottom`)**，提供 `50:50`、`60:40`、`40:60` 分屏比例预设，并支持一键**互换槽位顺序**。
  - **工作区三态联动**：未启动或未分屏时同时拉起两个应用并自动对齐分屏（支持冷启动窗口就绪轮询）；若两个应用均已处于前台分屏状态，再次按下快捷键即可同步隐藏整个工作区。
- **访达 (`Finder`) 专项适配与自定义目录**：内置支持 `/System/Library/CoreServices/Finder.app`（支持中英文搜索「访达」/「Finder」），可为访达指定自定义打开目录（主目录 / 桌面 / 下载 / 文稿或任意真实文件夹——自动拦截 `.app` 等包路径并安全回退至主目录 `~`），智能过滤桌面层并处理最小化隐藏。
- **Cryptex 系统应用兼容**：通过 `AppIconCache` 物化高清 `@2x` 图标并自动修复如 Safari 等位于 `/System/Volumes/Preboot/Cryptexes/...` 下的失效软链路径。

### 3. 可视化快捷键录制与四层冲突检测 (`ConflictDetector`)

- **清晰职责分层（防冲突）**：应用切换与工作区分屏快捷键支持 **1–2 个修饰键（`⌃ ⌥ ⇧ ⌘`）+ 字母/数字**；**3–4 个修饰键组合**专供 Hyper 键（Caps Lock）使用，彻底避免规则快捷键与 Hyper 组合键相互抢占。
- 录制快捷键时自动暂停现有切换规则触发，方便快速录入 `1–2` 修饰键目标热键。
- **四层实时异步检测**：所有快速与应用菜单冲突扫描均在后台任务 (`Task.detached`) 中异步执行，录制与编辑规则流畅不阻塞主线程：
  - **错误（阻止保存）**：应用内部已启用的重复快捷键。
  - **警告（确认后保存）**：macOS 系统符号热键（读取 `com.apple.symbolichotkeys`）及系统保留快捷键（`⌘Tab`、`⌘Space`、`⌘Q`、`⌘H` 等）。
  - **提示（参考信息）**：系统自定义应用快捷键（`NSUserKeyEquivalents`）、运行中应用菜单快捷键及常见通用热键（`⌘C`/`⌘V`/`⌘S`）。

---

## 技术架构与隐私安全保障

```text
物理 Caps Lock
   │
   ▼  (/usr/bin/hidutil UserKeyMapping: 0x700000039 -> 0x70000006D，保留其他映射)
F18 按键事件
   │
   ▼  (CGEventTap 全局监听 + 0x4859504552 自注入防递归 + 休眠/超时自愈)
HyperKeyStateMachine ──▶ 注入 Left ⌃⌥⇧⌘ Flags / 菜单栏与主界面键帽实时指示
   │
   ▼  (KeyCombo 匹配启用规则，录制模式下暂停触发)
AppSwitcher / WindowTiler (Bundle ID 校验) ──▶ 单应用三态切换 / 双应用工作区自动分屏 & 同步隐藏
```

- **零网络、纯本地与事件最小化读取**：不发起任何网络请求，不收集任何遥测或键盘输入内容；`CGEventTap` 热路径对非键盘事件（且未按住 Hyper 键时）直接快速放行，不读取 `CGEvent` 键盘字段，仅在按压非 `F18` 按键时惰性查询 `IsSecureEventInputEnabled()`。
- **非破坏性键位映射与受控子进程**：仅增删 Caps Lock 映射项并完整保留用户的其他 `UserKeyMapping`（如 Esc ↔ Grave）；调用 `/usr/bin/hidutil` 时锁定最小环境变量（`PATH=/usr/bin:/bin`、`LANG=C`）、1 MiB 输出读取上限与 2 秒超时保护。
- **`.cghidEventTap` 与安全输入加固**：优先使用硬件级 `.cghidEventTap` 保持与系统设置快捷键录制兼容（避免误判物理按键状态导致修饰键丢失），配合按压态 `IsSecureEventInputEnabled()` 监控（主线程 250ms Watchdog）、`.maskAlphaShift` 剥离、系统休眠及 `.tapDisabledByTimeout` 自动重置，防止 Hyper 修饰键残留卡死。
- **内存级偏好查询、TCC 隐私容器隔离与防符号链接**：用户菜单热键通过 `CFPreferences` / `cfprefsd` 内存接口按需读取（不直接扫描 `~/Library/Preferences` 原始文件），严格跳过音乐、照片、通讯录、日历、信息等 TCC 隐私保护 Bundle ID 及受保护目录；系统热键与配置文件通过 `SafePlistLoader` 拦截符号链接并限制文件体积，配置目录与 `config.json` 强制使用 `0700` / `0600` 权限（首次启动支持从旧版 `HyperSwitcher` 目录自动迁移配置）。

---

## 从源码构建与测试

需要 macOS 14.0+ 与 Xcode 或 Xcode Command Line Tools（Swift 6 / SPM）：

```bash
# 1. 编译与运行单元测试
swift build
swift test

# 如仅安装了 Command Line Tools（未安装完整 Xcode），请附加 Testing.framework 搜索路径：
swift test \
  -Xswiftc -F -Xswiftc /Library/Developer/CommandLineTools/Library/Developer/Frameworks \
  -Xlinker -rpath -Xlinker /Library/Developer/CommandLineTools/Library/Developer/Frameworks \
  -Xlinker -rpath -Xlinker /Library/Developer/CommandLineTools/Library/Developer/usr/lib

# 2. 构建并签名 Universal .app（输出 dist/Qord.app）
chmod +x scripts/build_app.sh scripts/build_dmg.sh scripts/generate_icon.swift
./scripts/build_app.sh

# 3. 打包 Universal DMG 与 SHA256SUMS.txt（输出 dist/Qord-v1.3.0-macOS-universal.dmg）
./scripts/build_dmg.sh
```

> **提示**：`scripts/build_app.sh` 会固定使用 `CFBundleIdentifier` (`com.bowen.Qord`) 执行 ad-hoc 签名，确保本地重复构建覆盖后 macOS TCC「设备控制和数据访问」（旧版为「辅助功能」）权限记录尽量保持稳定。

---

## 常见问题排查

- **在「系统设置 → 键盘 → 键盘快捷键」中录制 Hyper 组合键（如 `Caps Lock + 字母`）**
  - `v1.1.6` 将全局事件拦截升级为硬件级 `.cghidEventTap`（若无输入监控权限则自动回退 `.cgSessionEventTap`），并按真实按键顺序逐枚合成左修饰键 `flagsChanged` 事件，使系统设置及 macOS 全局快捷键能够准确识别并录制 Hyper 键组合。首次更新后如系统提示需要「输入监控」或「设备控制和数据访问」（旧版为「辅助功能」）权限，请在 **系统设置 → 隐私与安全** 中为 `Qord` 放行。

- **按下 Caps Lock 时旧版本曾弹出微信「语音输入 / 麦克风权限未开启」提示**
  - 在 macOS 底层，`F18` 功能键事件会默认附带 `SecondaryFn (Fn)` 标志位；`v1.1.4` 起 Qord 在合成修饰键事件时已严格过滤非标准标志位（仅保留 `Shift` / `Control` / `Option` / `Command`）并改用 `kVK_Command` 键码，彻底避免误触微信 4.2 默认的 `Fn` 语音输入热键。如仍有需要，也可在 **微信 → 设置 → 快捷键 → 语音输入** 中自行修改或关闭该全局热键。
- **Caps Lock 没有触发 Hyper 键，而是切换了大小写或无反应**
  - 检查主界面 Hyper 键开关是否为开启状态，也可直接点击窗口右上角状态胶囊（如 `● 已就绪`）查看实时 `hidutil` 映射与 `CGEventTap` 状态详情，或在终端执行 `hidutil property --get UserKeyMapping` 查看当前映射。
- **快捷键按下后无响应**
  - 确认顶部状态胶囊为绿色 **`● 已就绪`**（如覆盖安装后权限失效，请在 **系统设置 → 隐私与安全 → 设备控制和数据访问**［macOS 26 及更早版本为 **辅助功能**］中重新开关一次 `Qord`），并确认未处于快捷键录制状态。
- **异常强制退出后 Caps Lock 仍处于映射状态**
  - 重新打开一次 Qord 并关闭右上角 Hyper 键开关后再退出，或在终端执行 `hidutil property --set '{"UserKeyMapping":[]}'`。

---

## 版本记录 (Changelog)

- **v1.3.0**：正式更名为 **Qord**（取自 **Q**uad 四枚修饰键 + Ch**ord** 组合键和弦，原名 `HyperSwitcher`）；Bundle ID 更新为 `com.bowen.Qord`，首次启动时自动从旧目录 `~/Library/Application Support/HyperSwitcher/config.json` 无损迁移已有规则与修饰键配置；冲突扫描升级为 `cfprefsd` 内存查询并严格跳过音乐/照片/通讯录等 TCC 隐私保护容器与符号链接目录；同步更新双语 1080p 宣传片。
- **v1.2.1**：适配 **macOS 27+「系统设置 → 隐私与安全 → 设备控制和数据访问」** 权限名称（在 macOS 14–26 上自动保持显示「辅助功能」）；修复并完善三项核心边界保护：退出或关闭映射时完整保留/恢复用户原有的自定义非 `F18` Caps Lock 映射、强制重置 Hyper 状态时保留物理按住的右侧修饰键、工作区双应用选择器按 `Bundle ID` 去重防自配对；新增中英文双语 README 与 1080p 旁白宣传片。
- **v1.2.0**：新增**双应用「工作区」分屏切换 (`Workspace Split-Screen`)**（统一规则编辑器支持 1 或 2 个应用、左右/上下分屏布局、50:50 / 60:40 / 40:60 比例预设、槽位互换与工作区三态联动）；支持**自定义 3–4 键左修饰 Hyper 组合**（点击键帽自由切换并可还原默认）与**应用切换快捷键 1–2 修饰键上限约束**（与 Hyper 键清晰隔离）；修复 `.cghidEventTap` 下 Hyper + 按键传递并加入 `IsSecureEventInputEnabled()` 250ms 安全输入自愈及 `.maskAlphaShift` 剥离；打磨卡片对齐与列表圆角裁切细节；完成发布前安全/隐私加固与代码精简（`SafePlistLoader` / `ConfigStore` 符号链接拦截、`hidutil` 受限环境与有界读取、访达真实目录校验、`CGEventTap` 非键盘事件快速放行、后台异步冲突检测及 `NSSupportsAutomaticGraphicsSwitching` 支持）。
- **v1.1.6**：优化规则编辑弹窗中的快捷键录制器为紧凑集成胶囊样式（内置清除/取消图标）；访达（Finder）支持自定义打开目录（支持快速选择主目录/桌面/下载/文稿或任意文件夹）；事件拦截升级为硬件级 `.cghidEventTap`（自动回退 `.cgSessionEventTap`）并按真实按键顺序逐枚合成左修饰键 `flagsChanged` 事件，兼容 macOS 系统快捷键及系统设置录制。
- **v1.1.5**：将 Caps Lock Hyper 键升级为完整 4 键左修饰键组合 `left_shift + left_control + left_option + left_command`（`⌃⌥⇧⌘`），同步更新主界面 4 键帽视觉指示与菜单栏状态文案。
- **v1.1.4**：修复 `F18` 底层携带 macOS `SecondaryFn (Fn)` 标志位泄漏导致触发微信「语音输入 / 麦克风权限未开启」弹窗的问题（仅保留标准修饰键标志并改用 `kVK_Command` 键码发送合成事件）。
- **v1.1.3**：统一「裂变超维指令符 · Split-Horizon Command (`⌘`)」纯平黑曜蓝底应用图标与三态菜单栏图标；新增 Universal (Apple Silicon & Intel) DMG 打包与 GitHub Actions 自动发布流水线。
- **v1.1.1**：新增「访达 (`Finder`)」CoreServices 三态切换与选择器支持；新增 `AppIconCache` 修复 Safari 等 Cryptex 系统应用图标与旧配置路径自动自愈。
- **v1.1.0**：Apple Design UI / UX 全面重构（统一透明标题栏、物理雕塑感键帽、内嵌分组卡片、浮动胶囊提示、支持减少动态效果与降低透明度），完成安全与性能全面审计加固。

---

## 开源协议

本项目基于 [MIT License](LICENSE) 开源发布。
