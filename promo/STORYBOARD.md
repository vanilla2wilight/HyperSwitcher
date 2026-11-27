# HyperSwitcher ≤30s 推广视频分镜脚本与混剪方案 (26.0s / 1080p30)

## 1. 整体结构（总时长 26.0 秒，严格 ≤ 30 秒）

采用 **「AI 电影感实拍特写 + 代码级 1080p 原生 UI 动效」** 混合制片架构，既发挥 `Wan 2.2 A14B` / `LTX-2.5` 的物理材质光影表现力，又保证所有 macOS 修饰键符号（`⌃ ⌥ ⇧ ⌘ ⇪`）、SwiftUI 雕塑键帽与中文文案 100% 像素级锐利。

| 镜号 | 时间轴 | 时长 | 素材源 | 画面内容 | 核心文案 / 卖点 | 音效设计点 |
| :--- | :--- | :--- | :--- | :--- | :--- | :--- |
| **Shot 01** | `00:00 – 00:05.0` | `5.0s` | **Colab AI 微距实拍** (`ai_01_capslock_macro`) 或原生 3D 键盘 (`ui_01_intro_hero.mp4`) | 深空黑 MacBook Pro 键盘微距推镜，手指按下 `⇪ Caps Lock` 亮起克制的蓝光并传导至 `⇧ ⌃ ⌥ ⌘` | **把沉睡的 Caps Lock，变成原生 Hyper 键** · `hidutil + CGEventTap` 零内核驱动 | `01.22s` 剪刀脚清脆按压 + Cmaj9 泛音唤醒 |
| **Shot 02** | `00:05.0 – 00:10.5` | `5.5s` | **1080p 原生 UI 动效** (`ui_02_hyper_keycap.mp4`) | `MainWindowView` 真机级复刻：按住 `⇪ Caps` 时四枚 `SculptedKeycapView` 键帽同步下压高亮，顶部状态栏 `⌘` 图标实时切换反色激活态 | **物理雕塑键帽 · 3–4 键自由组合与状态栏同步** · 退出自动还原 | `06.20s` 键帽联动按压声 + 高频泛音 |
| **Shot 03** | `00:10.5 – 00:16.5` | `6.0s` | **1080p 原生 UI 动效** (`ui_03_tristate_split.mp4`) | 前半段 `⌥ S` 单键三态唤醒 Safari；后半段触发 `⌃ ⌥ D`，Xcode 与终端以 `60:40` 比例丝滑吸附分屏，底部弹出胶囊提示 | **单键三态秒切 · 双应用工作区一键分屏**（支持 `50:50` / `60:40` / 再次按下同步隐藏） | `11.16s` 单切触发 + `13.26s` 分屏吸附双响 |
| **Shot 04** | `00:16.5 – 00:21.5` | `5.0s` | **1080p 原生 UI 动效** (`ui_04_conflict_shield.mp4`) | 录制 `⌘ Space` 毫秒级提示 `SymbolicHotKeys` Spotlight 冲突警告 → 改按 `⌥ E` 变为绿色安全通过横幅 | **四层实时异步冲突检测** · `1–2` 键规则与 `3–4` 键 Hyper 职责分层零抢占 | `17.02s` 琥珀提示音 → `18.86s` 清澈通过和弦 |
| **Shot 05** | `00:21.5 – 00:26.0` | `4.5s` | **1080p 品牌片尾卡** (`ui_05_outro_card.mp4`) | 真实 `HyperSwitcher` 双色 `⌘` 应用图标柔光浮现 + 规格徽章 (`macOS 14.0+` / `Universal` / `无需 root` / `MIT 开源`) + GitHub 地址 | **HyperSwitcher** · `github.com/vanilla2wilight/HyperSwitcher` | `21.65s` 温暖主和弦收尾淡出 |

---

## 2. 目录文件说明

- `promo/hyperswitcher_promo_colab.ipynb`：一键在 Google Colab (`G4 96GB` / `H100 80GB`) 启动的 Notebook，自动安装 `Wan 2.2` / `LTX-2.5`、生成实拍微距镜头并与 `promo/clips/` 合成 26s 成片。
- `promo/scenes_renderer.html`：1920×1080 确定性时间轴 (`window.seekTo(t)`) 原生 UI 动效舞台。
- `promo/render_promo.py`：Playwright + Headless Chrome + FFmpeg 逐帧无丢帧渲染器与 48kHz 立体声音轨合成脚本。
- `promo/clips/`：
  - `ui_01_intro_hero.mp4` ~ `ui_05_outro_card.mp4`：5 段独立 1080p@30fps 模块化分镜；
  - `soundtrack_26s.wav`：与按键帧精确对齐的 26 秒环境音乐与机械按键音效；
  - `hyperswitcher_ui_promo_26s.mp4`：纯原生 UI 动效版完整 26 秒 1080p 成片（可直接发布，也可在 Colab 替换 Shot 01 为 AI 实拍镜头）。
