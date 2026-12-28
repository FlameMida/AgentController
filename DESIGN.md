---
version: alpha
name: AgentController V1 Design System
description: Native macOS SwiftUI + AppKit + SceneKit Liquid Glass design system for AgentController v1.0.0 (com.agentcontroller.app), covering 4 auto-detected physical Bluetooth remotes, live 3D-tracked callouts, fullscreen 3D inspection, decoupled voice studio with automatic IME hotkey probing, and 4 redesigned system overlays.
colors:
  primary: "#0066D6"
  primary-hover: "#0052AD"
  on-primary: "#FFFFFF"
  secondary: "#4B5563"
  tertiary: "#B45309"
  neutral: "#F5F5F7"
  surface: "#FFFFFF"
  surface-elevated: "#FBFBFD"
  surface-glass-dark: "#161923"
  on-surface: "#1D1D1F"
  on-surface-muted: "#52525B"
  on-glass-dark: "#F8FAFC"
  on-glass-dark-muted: "#CBD5E1"
  border-subtle: "#D2D2D7"
  success: "#15803D"
  warning: "#B45309"
  error: "#B91C1C"
  danger-fill: "#DC2626"
  unset-ink: "#6E6E73"
typography:
  headline-display:
    fontFamily: SF Pro Display
    fontSize: 22px
    fontWeight: 700
    lineHeight: 1.25
    letterSpacing: -0.02em
  headline-md:
    fontFamily: SF Pro Display
    fontSize: 16px
    fontWeight: 600
    lineHeight: 1.3
    letterSpacing: -0.01em
  headline-sm:
    fontFamily: SF Pro Text
    fontSize: 14px
    fontWeight: 600
    lineHeight: 1.35
  body-md:
    fontFamily: SF Pro Text
    fontSize: 13px
    fontWeight: 400
    lineHeight: 1.5
  body-sm:
    fontFamily: SF Pro Text
    fontSize: 12px
    fontWeight: 400
    lineHeight: 1.45
  label-lg:
    fontFamily: SF Pro Text
    fontSize: 12px
    fontWeight: 600
    lineHeight: 1.3
  label-md:
    fontFamily: SF Pro Text
    fontSize: 11px
    fontWeight: 500
    lineHeight: 1.3
  label-sm:
    fontFamily: SF Pro Text
    fontSize: 10px
    fontWeight: 600
    lineHeight: 1.2
  mono-meta:
    fontFamily: SF Mono
    fontSize: 11px
    fontWeight: 500
    lineHeight: 1.35
  keycap-symbol:
    fontFamily: SF Pro Display
    fontSize: 15px
    fontWeight: 600
    lineHeight: 1.0
rounded:
  none: 0px
  xs: 5px
  sm: 7px
  md: 10px
  lg: 14px
  xl: 20px
  full: 9999px
spacing:
  xs: 4px
  sm: 8px
  md: 12px
  lg: 16px
  xl: 20px
  xxl: 24px
  window-wide-w: 1160px
  window-wide-h: 744px
  window-narrow-w: 800px
  window-narrow-h: 816px
  sidebar-w: 224px
  narrow-breakpoint: 960px
components:
  button-primary:
    backgroundColor: "{colors.primary}"
    textColor: "{colors.on-primary}"
    typography: "{typography.label-lg}"
    rounded: "{rounded.sm}"
    padding: 8px
    height: 30px
  button-primary-hover:
    backgroundColor: "{colors.primary-hover}"
    textColor: "{colors.on-primary}"
  button-secondary:
    backgroundColor: "{colors.surface}"
    textColor: "{colors.on-surface}"
    typography: "{typography.label-lg}"
    rounded: "{rounded.sm}"
    padding: 8px
    height: 30px
  button-danger-hold:
    backgroundColor: "{colors.surface-glass-dark}"
    textColor: "{colors.on-glass-dark}"
    typography: "{typography.label-lg}"
    rounded: "{rounded.md}"
    padding: 12px
    height: 82px
  card-settings:
    backgroundColor: "{colors.surface}"
    textColor: "{colors.on-surface}"
    rounded: "{rounded.lg}"
    padding: 16px
  callout-badge:
    backgroundColor: "{colors.surface}"
    textColor: "{colors.on-surface}"
    typography: "{typography.body-sm}"
    rounded: "{rounded.md}"
    padding: 6px
    width: 148px
  callout-badge-fullscreen:
    backgroundColor: "{colors.surface-glass-dark}"
    textColor: "{colors.on-glass-dark}"
    typography: "{typography.body-sm}"
    rounded: "{rounded.md}"
    padding: 8px
    width: 178px
  keycap-chip:
    backgroundColor: "{colors.surface-elevated}"
    textColor: "{colors.on-surface}"
    typography: "{typography.keycap-symbol}"
    rounded: "{rounded.sm}"
    height: 30px
    padding: 8px
  keycap-tooltip:
    backgroundColor: "{colors.surface-glass-dark}"
    textColor: "{colors.on-glass-dark}"
    typography: "{typography.body-sm}"
    rounded: "{rounded.md}"
    padding: 10px
  overlay-glass-panel:
    backgroundColor: "{colors.surface-glass-dark}"
    textColor: "{colors.on-glass-dark}"
    rounded: "{rounded.xl}"
    padding: 20px
  orbit-wheel-lens:
    backgroundColor: "{colors.surface-glass-dark}"
    textColor: "{colors.on-glass-dark}"
    rounded: "{rounded.full}"
    size: 172px
  canvas-window:
    backgroundColor: "{colors.neutral}"
    textColor: "{colors.on-surface}"
    typography: "{typography.body-md}"
  subtitle-muted:
    backgroundColor: "{colors.surface}"
    textColor: "{colors.on-surface-muted}"
    typography: "{typography.body-sm}"
  overlay-hintbar:
    backgroundColor: "{colors.surface-glass-dark}"
    textColor: "{colors.on-glass-dark-muted}"
    typography: "{typography.label-md}"
    rounded: "{rounded.full}"
    padding: 8px
  divider-hairline:
    backgroundColor: "{colors.border-subtle}"
    height: 1px
  tag-live:
    backgroundColor: "{colors.success}"
    textColor: "{colors.on-primary}"
    typography: "{typography.label-sm}"
    rounded: "{rounded.full}"
    padding: 4px
  tag-override-dot:
    backgroundColor: "{colors.warning}"
    rounded: "{rounded.full}"
    size: 6px
  button-danger-hold-fill:
    backgroundColor: "{colors.danger-fill}"
    textColor: "{colors.on-primary}"
    typography: "{typography.label-lg}"
    rounded: "{rounded.md}"
    padding: 12px
  callout-badge-unset:
    backgroundColor: "{colors.surface}"
    textColor: "{colors.unset-ink}"
    typography: "{typography.body-sm}"
    rounded: "{rounded.md}"
    padding: 6px
    width: 148px
---

# AgentController V1 Design System

## Overview

**AgentController** (`v1.0.0`, Bundle ID `com.agentcontroller.app`, fixed signing identity `AgentController Dev`) is a native macOS hardware controller and voice bridge that turns supported Bluetooth TV remotes into a tactile, one-handed command surface for AI coding agents, music players, and everyday desktop workflows.

- **UI Framework & Native Craft**: Built strictly with 100% Apple native **SwiftUI + AppKit + SceneKit** (`NSVisualEffectView` / Liquid Glass materials on macOS Tahoe, native `SCNView` for real Blender `.usdz` meshes, `NSWorkspace.shared.icon(forFile:)` for desktop app icons, SF Symbols for system chrome). Zero third-party UI libraries are permitted.
- **Zero-Emoji Policy**: Emojis are strictly forbidden across every surface — main settings window, sidebar, modals, system overlays, menu bar panel, onboarding, and interactive prototypes. All iconography uses SF Symbols, custom vector glyphs, authentic brand logos, or hardware keycap symbols.
- **Hardware Auto-Detection**: The app automatically detects the connected remote via Bluetooth HID VID/PID and loads its dedicated 3D mesh, key layout, and HID usage map without any manual model switcher UI:
  1. **Xiaomi Bluetooth Remote 2 Pro (`RC003-MS`)** — 13 keys, `138.0 x 35.0 x 8.9 mm`, brushed silver aluminum (`VID 0x2717 / PID 0x32B8`).
  2. **Xiaomi Bluetooth Remote 2 (`RC001-MS`)** — 13 keys, `146.5 x 37.0 x 14.3 mm`, matte silver-grey arched back (`VID 0x2717 / PID 0x32B9`).
  3. **Google Chromecast Voice Remote (`G9N9N`, Snow)** — 15 keys, `122.0 x 38.0 x 18.0 mm`, Snow pebble with right-side physical volume keys and single charcoal Assistant key.
  4. **Google TV Streamer Voice Remote (`GY3LE`, Porcelain)** — 15 keys, `137.0 x 38.0 x 16.0 mm`, Porcelain elongated pebble with seamless vertical volume rocker and single stone-taupe Home key.
- **Brand Reset & Documentation Split**: Technical BLE/ATVV/HID/Audio architecture lives in `Architecture.md`; this `DESIGN.md` is the canonical visual, interaction, and component specification. Legacy MiRemote assets and upstream git remote links are removed in V1, and `README.md` is rewritten with real V1 screenshots after implementation.

## Colors

AgentController enforces a **Unified Color Principle** so color always carries a single unambiguous semantic meaning and never fluctuates arbitrarily between black and blue:

- **Primary (`#0066D6`, hover `#0052AD`, on-primary `#FFFFFF`)**: Apple System Blue accent reserved **exclusively** for the currently selected key, active focus ring, active primary action button, and selected 3D key highlight tint. Never tint unselected action text blue.
- **On-Surface Ink (`#1D1D1F`) & Muted Ink (`#52525B`)**: **Every mapped action label** (whether inherited from Global Default or overridden by the current scene) uses primary text ink (`#1D1D1F` in Light, `#F8FAFC` on dark glass) for calm, uniform legibility.
- **Tertiary / Override Indicator (`#B45309`, warm amber dot)**: A subtle `6px` warm amber indicator dot marks keys customized by the current scene override, cleanly separating "override status" from "selected focus".
- **Unset Ink (`#6E6E73`)**: Reserved strictly for unmapped / empty action slots (`未设置`).
- **Neutral Canvas (`#F5F5F7`) & Card Surface (`#FFFFFF`)**: Soft macOS grouped settings surface hierarchy in Light mode; translucent dark obsidian (`#161923` with `#F8FAFC` primary ink and `#CBD5E1` secondary ink) for Liquid Glass overlays, menu bar panel, and fullscreen 3D inspection.
- **Status Semantics**: Success (`#15803D`) for active hardware / live auto-follow / BlackHole ready / probed IME hotkey; Warning (`#B45309`) for missing driver or disconnected remote; Error & Danger Hold Fill (`#B91C1C` / `#DC2626`) for missing Accessibility permission and 3.0-second dangerous action confirmation.
- **Verified OEM Remote Material Accuracy (Synced with Updated Blender Master Models)**:
  - `RC003-MS`: Anodized silver chassis with **satin-black top and bottom end caps** (`Top end cap · black` / `Bottom end cap · black`), matching metallic silver Power/Voice domes with dark graphite icons (`#3F3F46`), charcoal D-pad ring with 4 subtle dimples, seamless dark volume trough with twin raised buttons, and bottom USB-C sleeve + opal charge diffuser.
  - `RC001-MS`: Silver-grey chassis with **textured black top and bottom end caps** and a **full-length arched AAA rear battery door** separated by a dark recessed side seam, charcoal black top Power (orange-red `#FF4D2A` glyph) and Voice (`#D4D4D8` glyph) domes, and charcoal lower key cluster.
  - `G9N9N`: Snow off-white body (`#F4F5F7`) with matching twin right-side physical volume keys separated by a recessed centre saddle, uniform `#5A5E64` legends, smoked top IR window, rear moulded `G` mark, and **only** the Assistant key in charcoal `#232427` with white glyph.
  - `GY3LE`: Porcelain warm off-white body (`#EEE9DF`), seamless vertical volume rocker, uniform `#5E5A53` legends, smoked top IR window, rear finder speaker cloth, and **only** the Home key in warm stone-taupe `#827C72` with `#F6F3ED` glyph.

## Typography

Typography relies exclusively on native Apple system fonts (**SF Pro Display**, **SF Pro Text**, and **SF Mono**) with tabular numerals (`font-variant-numeric: tabular-nums`) so countdowns, percentages, and gain values never jitter horizontally.

- **Headlines (`headline-display` 22px Bold / `headline-md` 16px SemiBold / `headline-sm` 14px SemiBold)**: Tight tracking (`-0.02em` to `-0.01em`) for page titles, hardware passport titles, and section card titles.
- **Body (`body-md` 13px Regular / `body-sm` 12px Regular)**: Generous `1.45`–`1.5` line-height for action labels, guidance callouts, and settings descriptions.
- **Labels & Technical Metadata (`label-lg` 12px / `label-md` 11px / `label-sm` 10px / `mono-meta` 11px SF Mono)**: Used for segmented controls, status tags, HID usage codes (`0x07:0x28`), VID/PID badges, and probed plist paths.
- **Hardware Keycap Symbol Typography (`keycap-symbol` 15px SemiBold)**: Trigger shortcuts must render with authentic macOS physical keycap glyphs (`⌥`, `⌃`, `⇧`, `⌘`, `⏎`, `⌫`, `⎋`, `⇥`, plus subtle corner side indicator `L`/`R` for left/right modifier distinction, or crisp `SF Mono` `F13`) rather than verbose English text strings such as `Right Option`. Hovering reveals the complete localized key description and probed configuration path.

## Layout

AgentController defines **two independent, purpose-built responsive window layouts** separated at a `960px` width breakpoint, plus strict stability guarantees:

- **Wide Window Layout (`1160px x 744px`, `>= 960px`)**:
  - `224px` translucent left sidebar + fluid detail pane.
  - Mapping page uses a two-column split: left `476px` interactive 3D / static 2D stage with balanced left & right callout columns, paired with a right-hand fixed-slot Key Inspector.
- **Independent Narrow Window Layout (`800px x 816px`, `< 960px`)**:
  - Not a squished wide view: tall enough by default (`816px` height) so the Mapping Showcase places a compact `172px`-wide 3D/2D pedestal on the left and a crisp 2-column key matrix on the right displaying **all 13 to 15 remote keys simultaneously with zero internal scrollbar**, stacked cleanly above the full-width Key Inspector.
  - Every card section header in narrow mode (especially `目标语音输入工具与触发快捷键`) uses an explicit **two-line vertical stack** (Line 1: title + status badge; Line 2: full-width subtitle) so titles never passively break an orphan character onto a second line.
  - **Zero Horizontal Overflow Guarantee (`scrollWidth <= clientWidth`)**: Every narrow-mode page (including Voice Studio with sculpted keycaps and hover tooltips) must fit strictly within the window width with zero horizontal scrollbar; trailing-column keycap tooltips anchor to the right edge so hovering never overflows or clips.
- **Zero-Jump Stability (`0.0px` Vertical Shift)**:
  - The Key Inspector always renders a fixed 3-slot list (`日常直按`, `长按动作`, `TV 专属模式`) plus a fixed-height `60px` contextual guidance slot (`原生输入保护` vs `自由映射键位`) so clicking between protected and free keys produces zero vertical layout shift; non-global scenes support explicit inherited-slot disabling (`Action.none`), one-click restore inheritance, and a trailing `22x22` quick-edit global entry.
  - The Scene Mode banner separates identity/match info (Row 1) from the scope switcher (`当前生效` | `全局默认`) and override counter (Row 2) so labels and controls never crowd each other.
- **Full-Width Voice Studio Rhythm**:
  - Voice settings stack three balanced full-width blocks (`实时音频链路与电平增益` -> `两行式 BlackHole 2ch 虚拟声卡卡` -> `两行标题 + 四品牌工具卡 + 热键探测与两步说明`), eliminating cramped half-width cards and empty bottom whitespace.

## Elevation & Depth

Depth is expressed through native macOS **Liquid Glass translucency**, **real 3D PBR studio lighting**, and **calm, non-flashing motion discipline**:

- **Translucent Material Tiers**: Sidebar, system overlays, menu bar `StatusGlassPanel`, and the Fullscreen 3D Preview backdrop use high-blur frosted glass (`backdrop-filter: blur(28px)` / `NSVisualEffectView`), gracefully degrading to opaque high-contrast surfaces when macOS Reduce Transparency is enabled.
- **Real 3D Stage (Coplanar Rotating Annotations) vs. Static Orthographic 2D**:
  - **3D Mode (`SceneKit SCNView` loading exported Blender `.usdz` in production; Three.js WebGL + `CSS3DRenderer` `.glb` in browser prototype)**: Studio environment reflections + soft key/fill/rim lighting render the exact physical geometry (including top/bottom black end caps, USB-C contacts, full-length rear battery door, moulded Google `G`, and side volume saddle). Callout cards and leader stems are mounted **coplanar on the remote's front plane (`Z = frontSurface + 0.65mm`) as child nodes of the remote root transform (`SCNPlane` / `SCNNode` in SceneKit; `CSS3DObject` in prototype)** so annotations **rotate, tilt, foreshorten, and zoom in rigid lockstep in the exact same 3D plane as the remote**, dissolving smoothly past ~83 degrees when flipping to inspect the rear housing.
  - **Fullscreen 3D Preview Overlay**: Opens a full-viewport translucent dark studio modal over the app window supporting free 360-degree orbit, scroll-wheel zoom, quick camera presets (`立体 3/4`, `正面`, `侧视`, `背面`), coplanar 3D rotating callouts, toggleable `显示全部标注 / 仅显当前键`, clickable 3D button meshes and cards, a live bottom key summary bar, and `Esc` / backdrop dismissal.
  - **Static Flat 2D Mode (`静态平面`)**: Strictly static, non-draggable 1:1 redrawn orthographic front diagram (`0deg` locked) matching the updated Blender master geometry (including satin-black top/bottom end caps on `RC003-MS`/`RC001-MS` and side volume saddle on `G9N9N`).
- **Native SwiftUI Directional Motion Grammar (Calm & Operation-Aligned)**:
  - Top-level page switches use brief subtle transitions (`<= 180ms`), while in-page layer/key switches never replay full-container fade flashes.
  - All 4 system overlays use restrained Apple native SwiftUI spring physics aligned strictly with the user's physical key direction (Left/Right/Up/Down/Top/Bottom/Clockwise/Counter-Clockwise), never exaggerated bounce or jarring full-panel blinks.

## Shapes

- **Corner Radius Hierarchy**: `20px` (`xl`) for floating system overlays and sheets; `14px` (`lg`) for grouped settings cards and the 3D stage frame; `10px` (`md`) for callout badges, tooltips, and system menu tiles; `7px` (`sm`) for macOS buttons, segmented controls, and hardware keycaps; `9999px` (`full`) for status dots, switches, and the Liquid Glass Orbit App Wheel.
- **Official Brand Icon Squircle (`22%` radius)**: All app and voice tool logos sit inside a uniform `22%` macOS squircle container with pixel-computed internal padding (never parent-relative percentage padding) and crisp vector/HiDPI raster assets (`>= 128px`).

## Components

### Sidebar & Hardware Passport

- Displays a **real miniature thumbnail** of the auto-detected physical remote, model name, hardware code, `自动识别` tag, and a clean vector `BatteryGlyph` + percentage (`86%`). Never display battery chemistry or charging port specs (no `Type-C 锂电` or `2xAAA`).
- Footer displays the currently active foreground scene's official brand logo + name + live connection dot.

### Mapping Stage & Layer Controls

- Two self-explanatory layer tabs: **`日常直按`** (normal tap) and **`TV 专属模式`** (per-app mode toggled via TV/Star key).
- View switcher pairs **`3D`** | **`静态平面`** (plus **`侧键`** on remotes with side volume buttons like `G9N9N`) alongside a dedicated **`全屏预览`** button.
- Clicking `跳主映射页编辑` on the currently active scene switches to the main Mapping page; clicking `弹窗编辑…` on any inactive scene opens an independent `SheetScaffold` modal dialog without altering the live active scene.

### Official Brand Logo System

- Desktop macOS apps resolve live native icons via `NSWorkspace.shared.icon(forFile:)`.
- CLI agents, PWAs, and built-in presets bundle verified official logos collected in `.spec-dev/brand-logos/`:
  - **Claude Code**: Official **Clawd** pixel mascot (`claude_code.svg`).
  - **Claude Desktop**: Official **Claude** starburst (`claude_desktop.svg`).
  - **Codex CLI**: Official **OpenAI Codex** mark (`codex_cli.svg`).
  - **ChatGPT App**: Official **ChatGPT** knot (`chatgpt_app.svg`).
  - **Antigravity Desktop (`agy`)**: Smooth official multi-color Antigravity mark (`agy.svg`).
  - **Antigravity CLI (`agy`)**: Authentic **12x10 rainbow pixel-art Antigravity mark** (`agy_cli.svg`).
  - **Pi Coding Agent (`pi.dev`)**: Official geometric Pi mark (`pi_agent.svg`, fixed deterministic fill).
  - **Music & Productivity & Voice**: Authentic official icons for Spotify, YouTube Music, QQ音乐, 网易云音乐, Google Chrome, 飞书, 腾讯 Chatterfly, 豆包输入法, and 网易叭哥说.

### Voice Studio & Automatic IME Hotkey Probing

- **BlackHole 2ch Card**: Two-line full-width layout separating title/status/UID/Developer-ID badges (Line 1) from safety copy and one-click install/re-verify button (Line 2). Strictly binds `BlackHole2ch_UID` and cuts audio forwarding immediately when voice is `Mac 麦克风` or `关闭`, never falling back to Mac speakers.
- **Voice Tool Header**: Two-line vertical stack (`目标语音输入工具与触发快捷键` + probe status tag on Line 1; subtitle on Line 2).
- **Automatic Hotkey Probing & Keycap Symbols**:
  - Automatically probes each tool's real macOS configuration on launch and via `重新探测`:
    - **腾讯 Chatterfly**: `~/Library/Application Support/Chatterfly/InputMethod/ChatterflyPY.users/*/UserPreferences.plist` -> `YBSpeechShortcut_voice.keyNames` (verified `RightOption` -> **`⌥` with `R` mark**).
    - **豆包输入法**: `~/Library/Preferences/com.bytedance.inputmethod*.plist` & `DoubaoIme` config -> **`⌥` (`R`)**.
    - **网易叭哥说**: `~/Library/Application Support/bageshuo/settings.json` / preferences -> **`⌃` (`R`)**.
    - **其他输入法 / 系统听写**: `~/Library/Preferences/com.apple.symbolichotkeys.plist` (ID 164) or user recording -> **`F13`** / symbol keycaps.
  - Displays sculpted physical keycap symbols directly on each tool card and in the trigger bar; hovering shows a dark glass tooltip with the full localized key text, keyCode, and exact probed file path.

### General Settings & Menu Bar Panel

- **General Settings**: Hardware Auto-Detection Passport (with direct link to 3-views & 3D preview), **`不在 Dock 栏常驻`** switch (`NSApp.setActivationPolicy(.accessory / .regular)`, default ON), Launch at Login (`SMAppService`), multi-display HUD preference, Secure Input Protection toggle, ATVV `MIC_EXTEND` keep-alive toggle, AI Agent Hooks (`events.sock`) toggle, and `AgentController v1.0.0` (`com.agentcontroller.app`) footer.
- **Menu Bar `StatusGlassPanel`**: Remote miniature thumbnail + status + battery percentage, **dedicated standalone `当前启用场景` row** (showing active scene logo, name, `自动跟随` pill, and `映射 >` jump button), pause takeover switch, quick voice-source segmented control, and settings/diagnostics actions.

### Four Redesigned System Overlays (with Native SwiftUI Directional Motion)

1. **Window Switcher**: Dark frosted glass card deck with miniature window previews, official app icons, default pre-selection of `index = 1` (previous window), and scope toggle (All Spaces -> Current App -> Close). **SwiftUI Motion**: `@Namespace` + `.matchedGeometryEffect(id: "winFocus", in: ns)` with `.animation(.snappy(duration: 0.24, extraBounce: 0.04), value: selectedIndex)` glides the System Blue focus ring horizontally along the exact Left/Right press direction, with zero full-panel flash.
2. **App Control Mode HUD**: Non-activating top Dynamic Island entrance banner with 4-key cheat-strip, persistent bottom-right corner badge while active, and single-line bottom `HintBarView` (also shown during Secure Input protection mode to display genuinely available kernel-native keys). Auto-switches when the foreground macOS app changes and auto-returns on switch-away. **SwiftUI Motion**: `.transition(.move(edge: .top).combined(with: .scale(scale: 0.94, anchor: .top)).combined(with: .opacity))` + `.animation(.spring(response: 0.32, dampingFraction: 0.82))` drops smoothly from the menu bar on enter and retracts upward on exit; corner badge enters via `.move(edge: .trailing)`; menu bar speech bubble and `HintBarView` use persistent value-type content views with off-screen width measurement, `CATransaction` atomic frame commit, and synchronized window-level `NSAnimationContext` `alphaValue` fade-in (`0.16s easeOut`) / fade-out (`0.18s easeIn`, `0.08s` under Reduce Motion); foreground app switches slip horizontally along the switching direction.
3. **System Function Menu**: 3x3 grid using macOS native system icons above a clearly demarcated danger zone (`退出当前 App`, `锁定屏幕`, `显示器睡眠`). **SwiftUI Motion**: 2D directional focus glide via `.matchedGeometryEffect(id: "sysTileFocus", in: ns)` + `.animation(.snappy(duration: 0.20))` moves smoothly along Up/Down/Left/Right vectors across rows and columns. Confirming any dangerous action requires **holding OK (or pointer) continuously for 3.0 seconds**, rendered via `.scaleEffect(y: progress, anchor: .bottom)` + `.animation(.linear(duration: 3.0))` bottom-to-top vertical red fill (`0% -> 100%`) with `.contentTransition(.numericText(countsDown: true))` live countdown and `.animation(.smooth(duration: 0.18))` downward drain-back if released early.
4. **Liquid Glass Orbit App Wheel**: Translucent floating glass orbit ring holding up to 8 recent apps with authentic brand logos, paired with a centered frosted lens displaying the active app icon, name, category badge, and a thin outer 3-second radial countdown bezel. **SwiftUI Motion**: Continuous shortest-arc angular rotation via `.animation(.interactiveSpring(response: 0.30, dampingFraction: 0.82), value: cumulativeAngle)` turns strictly clockwise (`+45deg`) or counter-clockwise (`-45deg`) matching the user's Left/Right press without ever snapping backward across 360 degrees, paired with a matching directional `.offset(x: dir * 16)` center lens swap.

## Do's and Don'ts

- **Do** use native `SwiftUI`, `AppKit`, and `SceneKit` components exclusively, matching macOS Tahoe Liquid Glass and HIG proportions.
- **Do** mount 3D callout annotations coplanar on the remote's 3D rotation plane so badges and leader lines rotate, tilt, and zoom together with the 3D remote, and provide a one-click Fullscreen 3D Preview overlay for all 4 remotes.
- **Do** use restrained native SwiftUI directional spring animations (`.snappy`, `.spring`, `.interactiveSpring`, `matchedGeometryEffect`, `.move(edge:)`) aligned with the user's physical operation direction across all 4 overlays.
- **Do** ensure zero horizontal scrolling (`scrollWidth <= clientWidth`) across every page in narrow window mode (`800x816`), keeping hover tooltips contained inside the viewport.
- **Do** render voice trigger shortcuts as macOS physical keycap symbols (`⌥`, `⌃`, `⇧`, `⌘`, `F13`) populated by automatic IME config probing, revealing the full key name and config path on hover.
- **Do** stack section titles and subtitles on two clean lines in narrow windows so headings never wrap a single orphan character.
- **Do** require a continuous `3.0s` bottom-to-top fill hold for all dangerous actions in the System Function Menu and maintain a dedicated `当前启用场景` row in the Menu Bar panel.
- **Don't** use emojis anywhere in UI surfaces, overlays, icons, or prototypes.
- **Don't** expose a manual remote-model dropdown or display battery chemistry text (`Type-C 锂电` / `2xAAA`) in the production UI.
- **Don't** allow dragging or rotation in `静态平面` (Static Flat 2D) mode, and never replay full-container fade/pop animations on in-page clicks or overlay selection changes.
- **Don't** color unselected action labels blue; reserve System Blue strictly for active selection/focus and warm amber dots strictly for scene overrides.
- **Don't** fall back to Mac built-in speakers when `BlackHole2ch_UID` is missing or when voice input is switched to `Mac 麦克风` or `关闭`.
