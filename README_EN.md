<div align="center">
  <img src="docs/assets/icon.png" width="128" alt="Qord Icon" />
  <h1>Qord</h1>
  <p><strong>Zero-driver, lightweight native macOS Caps Lock → Hyper Key (<code>⌃⌥⇧⌘</code>), single-shortcut 3-state app switcher &amp; dual-app workspace split-screen tiler</strong></p>

  <p>
    <img src="https://img.shields.io/badge/macOS-14.0%2B-0A84FF?style=flat-square&logo=apple&logoColor=white" alt="macOS 14.0+" />
    <img src="https://img.shields.io/badge/Arch-Universal%20(Apple%20Silicon%20%26%20Intel)-5E5CE6?style=flat-square" alt="Universal Binary" />
    <img src="https://img.shields.io/badge/Swift-6-F05138?style=flat-square&logo=swift&logoColor=white" alt="Swift 6" />
    <img src="https://img.shields.io/badge/License-MIT-34C759?style=flat-square" alt="License: MIT" />
  </p>

  <p>
    <a href="README.md">简体中文</a> · <strong>English</strong>
  </p>
</div>

---

**Qord** (from **Q**uad + Ch**ord**) is a lightweight macOS utility written in pure native Swift, AppKit, and SwiftUI. Built entirely on macOS's built-in **`hidutil` + `CGEventTap`**, it remaps **Caps Lock → Hyper Key (`⌃⌥⇧⌘` / `left_shift + left_control + left_option + left_command`)**, pairs it with Raycast-style **3-state single-shortcut app toggling** and **dual-app workspace split-screen tiling**, and guards your bindings with **4-layer real-time shortcut conflict detection**—with zero kernel extensions, zero DriverKit virtual devices, and no `root` background daemons.

https://github.com/user-attachments/assets/15f10bac-67cd-44a8-ad7d-8bd91b239c64

<p align="center">
  <sub>🎬 English Promo Video (click the top-right speaker icon to unmute)</sub>
</p>

---

## Download &amp; Install

### 1. Download the Universal DMG

👉 **[Download the latest DMG from GitHub Releases](../../releases/latest)**

Download `Qord-v1.3.0-macOS-universal.dmg` (supports both Apple Silicon M-series and Intel Macs). Optionally verify `SHA256SUMS.txt`:

```bash
shasum -a 256 -c SHA256SUMS.txt
```

### 2. Drag to Applications

1. Double-click `Qord-v1.3.0-macOS-universal.dmg`.
2. Drag **`Qord.app`** into the **`Applications`** folder alias, then eject the disk image.

### 3. Opening an Unnotarized Open-Source App (Gatekeeper)

Because this personal open-source project is ad-hoc signed rather than notarized with a paid Apple Developer certificate, macOS Gatekeeper may prompt on first launch. Allow it using either method:

- **GUI method**: Try opening the app once, then go to **System Settings → Privacy &amp; Security**, scroll down to the Security section, click **"Open Anyway"**, and confirm with your password.
- **One-line Terminal method (strip quarantine attribute)**:
  ```bash
  xattr -cr /Applications/Qord.app
  ```

### 4. One-Time Device Control and Data Access Permission (Accessibility on Earlier macOS)

Qord runs **100% locally offline**. Intercepting global key events requires a one-time macOS **Device Control and Data Access** grant (named **Accessibility** on macOS 26 and earlier):

1. If an orange banner appears on first launch, click **"Open System Settings"** (or navigate to **System Settings → Privacy &amp; Security → Device Control and Data Access**, or **Accessibility** on macOS 26 and earlier).
2. Enable the toggle next to **`Qord`** (on macOS 27+, approve the **System &amp; App Protection Override** confirmation sheet if prompted).
3. Return to Qord and click **"Recheck"**—once the top status pill turns green (**`● Ready`**), you're good to go.

---

## Why Qord? (vs. Karabiner-Elements)

If all you want is turning Caps Lock into a reliable Hyper Key and jumping between favorite apps or split-screen workspaces in one keystroke, Qord offers a minimal, auditable, low-intrusion native alternative:

| Dimension | Qord | Karabiner-Elements |
| :--- | :--- | :--- |
| **Core Mechanism** | Built-in `hidutil` + `CGEventTap` | Installs DriverKit virtual HID keyboard driver |
| **Privilege Model** | Standard user **Device Control and Data Access** (Accessibility) permission only (**no `root`**) | System Extension approval + `root` privileged daemons |
| **3-State App &amp; Workspace Switch** | **Out of the box**: Launch / Focus / Hide (single app, dual-app split-screen &amp; custom Finder folders) | Requires hand-written JSON complex modifications or shell scripts |
| **Conflict Detection** | Built-in 4-layer async conflict scanner (system hotkeys, app menus, internal duplicates) | No built-in visual conflict detector |
| **Code Footprint &amp; Auditability** | Compact pure Swift codebase, zero network access, easy to build from source | Large multi-process C++ driver architecture |
| **Clean Exit Restoration** | Automatically restores Caps Lock on quit or `SIGINT`/`SIGTERM` (preserving custom non-F18 mappings) | Relies on background daemons to maintain virtual HID state |

---

## Key Features

### 1. Caps Lock → Hyper Key (`⌃⌥⇧⌘`) &amp; Live Menu Bar Status

- Uses `/usr/bin/hidutil` to remap physical Caps Lock (`0x700000039`) to `F18` (`0x70000006D`), then synthesizes `left_shift + left_control + left_option + left_command` (`⌃⌥⇧⌘`) in real time via `CGEventTap` while preserving any physically held right-side modifiers.
- **Customizable 3–4 Modifier Hyper Key**: Click the `⇧ Shift`, `⌃ Ctrl`, `⌥ Opt`, or `⌘ Cmd` sculpted keycaps on the main card to toggle individual left modifiers (minimum 3 modifiers enforced; click "Reset Default" anytime to restore all four).
- Tactile `SculptedKeycapView` keycaps animate live as you hold Caps Lock, synced 1:1 with the menu bar icon (`MenuBarIconRenderer`) across **Ready / Active / Disabled** states:

<div align="center">
  <img src="docs/assets/menubar-states.png" width="360" alt="Qord Menu Bar Icon States (Ready, Active, Disabled)" />
</div>

### 2. 3-State App Toggle &amp; Dual-App Workspace Split-Screen (`AppSwitcher` &amp; `WindowTiler`)

- **Single-App 3-State Toggle**: Ships with a ready-to-use **`⌥ + S` → Safari** rule. Pressing a bound shortcut inspects the target app in real time:
  1. **Not running**: Launches the app and brings it to the front.
  2. **Frontmost and visible**: Hides (`hide`) the app immediately.
  3. **In background or hidden**: Unhides and activates all windows to the front.
- **Dual-App Workspace Split-Screen**: Pick **1 app** (single toggle) or **2 apps** (workspace split-screen) in the unified rule editor:
  - **Flexible Layouts &amp; Ratios**: Choose **Left / Right** or **Top / Bottom** tiling with `50:50`, `60:40`, or `40:60` presets and one-click **slot swapping**.
  - **Coordinated 3-State Workspace**: Launches/unhides both apps and snaps their windows into place (with cold-launch window readiness polling); pressing the shortcut again while both apps are frontmost and tiled hides the entire workspace together.
- **Dedicated Finder Support &amp; Custom Folders**: First-class support for `/System/Library/CoreServices/Finder.app` with optional custom target folders (`~`, `~/Desktop`, `~/Downloads`, `~/Documents`, or any real directory—safely rejecting `.app`/package bundles), desktop-window filtering, and minimize fallback.
- **Cryptex System App Self-Healing**: `AppIconCache` materializes crisp `@2x` icons and automatically heals stale `/System/Volumes/Preboot/Cryptexes/...` symlinks for apps like Safari.

### 3. Visual Shortcut Recorder &amp; 4-Layer Conflict Detection (`ConflictDetector`)

- **Clean Modifier Separation**: App &amp; workspace rules use **1–2 modifiers (`⌃ ⌥ ⇧ ⌘`) + A–Z / 0–9**, while **3–4 modifier combos** are reserved exclusively for your Hyper Key—eliminating accidental overlap between Hyper chords and app rules.
- Existing switch rules automatically pause while recording a new shortcut.
- **4-Layer Asynchronous Conflict Scanner**: Runs off the main thread via `Task.detached` for zero UI jank:
  - **Error (Blocks Save)**: Duplicate shortcut already assigned to another internal rule.
  - **Warning (Requires Confirmation)**: Active macOS symbolic hotkeys (`com.apple.symbolichotkeys`) and system-reserved shortcuts (`⌘Tab`, `⌘Space`, `⌘Q`, `⌘H`, etc.).
  - **Info (Advisory)**: User custom menu equivalents (`NSUserKeyEquivalents`), live frontmost app menu bar shortcuts (`AXMenuBar`), and standard cross-app conventions (`⌘C`, `⌘V`, `⌘S`, etc.).

---

## Architecture, Security &amp; Privacy

```text
Physical Caps Lock
   │
   ▼  (/usr/bin/hidutil UserKeyMapping: 0x700000039 -> 0x70000006D, preserving other mappings)
F18 Key Event
   │
   ▼  (Global CGEventTap + 0x4859504552 loop guard + sleep / timeout / Secure Input self-healing)
HyperKeyStateMachine ──▶ Injects Left ⌃⌥⇧⌘ Flags / Live Menu Bar & Sculpted Keycap Feedback
   │
   ▼  (KeyCombo match against enabled rules; paused during shortcut recording)
AppSwitcher / WindowTiler (Bundle ID verified) ──▶ 3-State App Toggle / Dual-App Split-Screen & Hide
```

- **Zero Network, 100% Local &amp; Minimal Event Inspection**: Makes zero network requests and collects zero telemetry or keystroke logs. Non-keyboard events fast-path straight through `CGEventTap` without reading keyboard fields when Hyper is not held, and `IsSecureEventInputEnabled()` is queried lazily only on non-`F18` presses.
- **Non-Destructive Key Remapping &amp; Bounded Subprocess**: Preserves all non-Caps Lock `UserKeyMapping` entries (such as Esc ↔ Grave) as well as any pre-existing user Caps Lock mapping on exit; invokes `/usr/bin/hidutil` with a locked minimal environment (`PATH=/usr/bin:/bin`, `LANG=C`), a 1 MiB output cap, and a 2-second timeout.
- **Hardware-Level `.cghidEventTap` &amp; Secure Input Self-Healing**: Prefers `.cghidEventTap` (falling back to `.cgSessionEventTap` if needed) and synthesizes individual left modifier `flagsChanged` steps so macOS System Settings and global shortcut recorders recognize Hyper combos natively; pairs a 250ms `IsSecureEventInputEnabled()` watchdog, `.maskAlphaShift` &amp; `.maskSecondaryFn` stripping, and sleep / `.tapDisabledByTimeout` auto-reset to prevent stuck modifiers.
- **In-Memory `cfprefsd` Queries, TCC Privacy Isolation &amp; Symlink Rejection**: Queries custom menu equivalents via `CFPreferences` in-memory APIs (without touching raw plist files in `~/Library/Preferences`) while strictly skipping TCC-protected media/personal-data bundle IDs (Music, Photos, Contacts, Calendars, Messages, etc.) and protected directories. System hotkeys and config files enforce regular-file checks and symlink rejection; config directory and `config.json` enforce `0700` / `0600` POSIX permissions (with automatic first-launch migration from legacy `HyperSwitcher` configs).

---

## Build &amp; Test from Source

Requires macOS 14.0+ and Xcode or Xcode Command Line Tools (Swift 6 / Swift Package Manager):

```bash
# 1. Build and run unit tests
swift build
swift test

# If only Command Line Tools are installed (without full Xcode.app), add Testing.framework search paths:
swift test \
  -Xswiftc -F -Xswiftc /Library/Developer/CommandLineTools/Library/Developer/Frameworks \
  -Xlinker -rpath -Xlinker /Library/Developer/CommandLineTools/Library/Developer/Frameworks \
  -Xlinker -rpath -Xlinker /Library/Developer/CommandLineTools/Library/Developer/usr/lib

# 2. Build and ad-hoc sign Universal .app (outputs dist/Qord.app)
chmod +x scripts/build_app.sh scripts/build_dmg.sh scripts/generate_icon.swift
./scripts/build_app.sh

# 3. Package Universal DMG and SHA256SUMS.txt (outputs dist/Qord-v1.3.0-macOS-universal.dmg)
./scripts/build_dmg.sh
```

> **Tip**: `scripts/build_app.sh` ad-hoc signs the bundle with a stable `CFBundleIdentifier` (`com.bowen.Qord`) so macOS TCC Device Control and Data Access (Accessibility) grants remain as stable as possible across local rebuilds.

---

## Troubleshooting

- **Recording Hyper shortcuts (e.g. `Caps Lock + Letter`) in macOS System Settings → Keyboard → Keyboard Shortcuts**
  - Starting in `v1.1.6`, Qord uses `.cghidEventTap` (with automatic `.cgSessionEventTap` fallback) and posts ordered left-modifier `flagsChanged` steps so System Settings and third-party launchers detect Hyper chords cleanly. Grant **Device Control and Data Access** (or **Accessibility** on earlier macOS) / **Input Monitoring** in **System Settings → Privacy &amp; Security** if prompted.
- **Pressing Caps Lock previously triggered WeChat's `Fn` voice-input prompt**
  - macOS attaches `SecondaryFn (Fn)` flags to hardware `F18` events by default. Since `v1.1.4`, Qord strips non-standard flags (keeping only standard/device `Shift`, `Control`, `Option`, and `Command` masks) and posts synthetic modifier steps with left modifier key codes so `Fn` hotkeys never misfire.
- **Caps Lock still toggles uppercase instead of acting as Hyper**
  - Ensure the Hyper Key switch is turned on in the main window, click the top-right status pill (`● Ready`) to inspect live `hidutil` and `CGEventTap` diagnostics, or check `hidutil property --get UserKeyMapping` in Terminal.
- **Shortcuts aren't responding**
  - Confirm the top status pill shows green **`● Ready`** (re-toggle `Qord` in **System Settings → Privacy &amp; Security → Device Control and Data Access**—or **Accessibility** on macOS 26 and earlier—if you overwrote an older `.app` build) and verify no shortcut recorder is currently active.
- **Caps Lock stays remapped after a force-kill (`SIGKILL`)**
  - Relaunch Qord and toggle Hyper Key off before quitting, or run `hidutil property --set '{"UserKeyMapping":[]}'` in Terminal.

---

## Changelog

- **v1.3.0**: Rebranded to **Qord** (**Q**uad modifiers + Ch**ord**, formerly `HyperSwitcher`); updated `CFBundleIdentifier` to `com.bowen.Qord` with automatic first-launch rule &amp; modifier migration from `~/Library/Application Support/HyperSwitcher/config.json`; hardened shortcut conflict scanning to query `cfprefsd` in memory while skipping TCC-protected media/privacy bundle IDs and symlinked directories; refreshed bilingual 1080p promo videos.
- **v1.2.1**: Adapted permission UI and documentation to **macOS 27+ "Device Control and Data Access"** (automatically displaying "Accessibility" on macOS 14–26); preserved/restored pre-existing custom non-`F18` Caps Lock mappings on toggle-off/exit, retained physical right-side modifiers across forced Hyper state resets, and deduplicated workspace app selection by `Bundle ID`; added bilingual Chinese/English READMEs and voiced 1080p promo videos.
- **v1.2.0**: Added **Dual-App Workspace Split-Screen** (1 or 2 apps per rule, Left/Right &amp; Top/Bottom layouts, `50:50` / `60:40` / `40:60` ratios, slot swapping, and 3-state workspace toggle); added **customizable 3–4 left-modifier Hyper Key** and **1–2 modifier rule cap**; improved `.cghidEventTap` Hyper delivery, 250ms `IsSecureEventInputEnabled()` watchdog, `.maskAlphaShift` stripping, and security/privacy hardening (`SafePlistLoader` / `ConfigStore` symlink guards, bounded `hidutil` execution, real-folder validation for Finder, fast-path non-keyboard events, and background conflict scanning).
- **v1.1.6**: Redesigned compact pill shortcut recorder; added custom target directory support for Finder; upgraded to `.cghidEventTap` with sequential left-modifier `flagsChanged` synthesis for full System Settings shortcut recording compatibility.
- **v1.1.5**: Upgraded default Hyper Key to full 4-key left modifiers (`left_shift + left_control + left_option + left_command` / `⌃⌥⇧⌘`) with updated 4-keycap UI and menu bar status.
- **v1.1.4**: Stripped `SecondaryFn (Fn)` flags from `F18` events to prevent triggering `Fn`-based voice dictation popups.
- **v1.1.3**: Unified "Split-Horizon Command (`⌘`)" app icon and 3-state menu bar icon; added Universal (`arm64 + x86_64`) DMG packaging and GitHub Actions CI/Release workflow.
- **v1.1.1**: Added Finder (`CoreServices`) 3-state switching and `AppIconCache` Cryptex path self-healing.
- **v1.1.0**: Full Apple Design UI/UX overhaul (unified transparent titlebar, sculpted physical keycaps, inset grouped cards, floating toast feedback, Reduce Motion &amp; Reduce Transparency accessibility support).

---

## License

Released under the [MIT License](LICENSE).
