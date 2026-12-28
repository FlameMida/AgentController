<p align="center">
  <img src="./assets/brand-e/readme/en/hero.svg" width="100%" alt="AgentController turns a Bluetooth TV remote into a one-handed macOS controller and routes its microphone into voice input.">
</p>

<p align="center">
  <a href="./README.md">简体中文</a> ·
  <strong>English</strong> ·
  <a href="./README.ja.md">日本語</a> ·
  <a href="./README.ko.md">한국어</a>
</p>

<p align="center">
  <a href="https://flamemida.github.io/AgentController/en/">Website</a> ·
  <a href="https://flamemida.github.io/AgentController/">中文官网</a> ·
  <a href="https://github.com/FlameMida/AgentController/issues/new/choose">Report an Issue</a>
</p>

<p align="center">
  <a href="#01-overview">Overview</a> ·
  <a href="#02-gallery">Gallery</a> ·
  <a href="#03-installation">Installation</a> ·
  <a href="#04-features--architecture">Features &amp; Tech</a> ·
  <a href="#05-acknowledgments--licenses">Licenses</a> ·
  <a href="#06-contributing--feedback">Contributing</a>
</p>

<p align="center">
  <code>v1.2.1</code> · <code>macOS 14+ (Apple Silicon)</code> · <code>Native Swift 6 · Zero Dependencies</code> · <a href="./LICENSE">GPL-3.0</a> · <a href="./DESIGN.md">DESIGN.md</a> · <a href="./Architecture.md">Architecture.md</a>
</p>

---

<a id="01-overview"></a>
<p align="center">
  <img src="./assets/brand-e/readme/en/section-01.svg" width="100%" alt="01 Overview: dual BLE HID and ATVV channels for one-handed macOS AI Agent control.">
</p>

**AgentController** is a native one-handed macOS control console built for AI Agent developers (Bundle ID: `com.agentcontroller.app`). It turns an off-the-shelf Bluetooth TV remote into a tactile desktop command deck through two physically isolated BLE channels:

- **Key Channel (BLE HID)**: Directional pad, OK, Back, Menu, Home, and dedicated App-Control keys automatically switch profiles based on the frontmost app and active terminal CLI process. It never uses destructive HID device seize, keeping your real keyboard, mouse, and media keys intact.
- **Voice Channel (BLE ATVV)**: Hold the remote's microphone button to stream `16 kHz IMA ADPCM` audio directly through the bundled, Apple-notarized **BlackHole 2ch** virtual audio driver into Tencent Chatterfly, Doubao IME, NetEase Bageshuo, or macOS System Dictation.
- **Native & Zero-Dependency**: Written purely in Swift 6, SwiftUI, AppKit, SceneKit, and ScreenCaptureKit. Runs in menu-bar-only Accessory mode by default (no Dock clutter), paired with four dark obsidian Liquid Glass system overlays featuring restrained directional motion.

---

<a id="02-gallery"></a>
<p align="center">
  <img src="./assets/brand-e/readme/en/section-02.svg" width="100%" alt="02 Gallery: auto-detected remotes and real V1 macOS interface captures.">
</p>

### Auto-Detected Hardware Lineup (Orthographic Blender Renders)

When paired over Bluetooth, AgentController reads HID `VID/PID` or BLE Device Information Service (DIS) identifiers to load the matching SceneKit 3D mesh, 2D artwork, and physical keymap automatically:

<p align="center">
  <img src="./assets/brand-e/readme/hardware-lineup.png" width="100%" alt="Four auto-detected remotes at a common physical scale. From left to right, RC003-MS, RC001-MS, G9N9N and GY3LE. Orthographic Blender renders.">
</p>

| Model | Display Name | Dimensions (mm) | Keys | Auto-Detection Signature |
| --- | --- | --- | --- | --- |
| **RC003-MS** | Xiaomi Bluetooth Remote 2 Pro | `138.0 × 35.0 × 8.9` | 13 keys | `VID 0x2717 · PID 0x32B8` |
| **RC001-MS** | Xiaomi Bluetooth Remote 2 | `146.5 × 37.0 × 14.3` | 13 keys | `VID 0x2717 · PID 0x32B9` |
| **G9N9N** | Chromecast Voice Remote | `122.0 × 38.0 × 18.0` | 15 keys (with side volume) | `VID 0x18D1 · PID 0x9450` |
| **GY3LE** | Google TV Streamer Remote | `137.0 × 38.0 × 16.0` | 15 keys (with side &amp; Star key) | `BLE DIS · GY3LE` |

### V1 Settings Window & Core Workflows

<table>
  <tr>
    <td width="50%" valign="top">
      <img src="./assets/readme/screenshots/mapping-wide-dark.png" width="100%" alt="Wide 1160×744 Key Mapping page with floating Liquid Glass sidebar, coplanar 3D callouts, and zero-jump 3-slot inspector.">
      <p align="center"><sub><strong>Wide 3D Key Mapping (1160×744)</strong><br>Hardware passport, 2-row Scene Mode Banner, coplanar 3D callouts, and fixed 3-slot inspector</sub></p>
    </td>
    <td width="50%" valign="top">
      <img src="./assets/readme/screenshots/mapping-narrow-dark.png" width="100%" alt="Narrow 800×816 Key Mapping layout with 172px 3D pedestal and 2-column zero-scroll full key matrix.">
      <p align="center"><sub><strong>Dedicated Narrow Layout (&lt; 960px Breakpoint)</strong><br>184px sidebar, 172px 3D pedestal + 2-column zero-scroll key matrix + full-width inspector</sub></p>
    </td>
  </tr>
  <tr>
    <td width="50%" valign="top">
      <img src="./assets/readme/screenshots/fullscreen-3d-dark.png" width="100%" alt="Fullscreen 3D interactive preview over dark obsidian frosted glass with 4 camera presets and bottom 3-slot bar.">
      <p align="center"><sub><strong>Fullscreen 3D Interactive Preview</strong><br>Obsidian frosted backdrop, 178px callouts, 4 camera presets, tap backdrop or Esc to exit</sub></p>
    </td>
    <td width="50%" valign="top">
      <img src="./assets/readme/screenshots/profiles-modal-dark.png" width="100%" alt="Standalone 970×642 modal editor for inactive scene Spotify without disturbing the active Claude Code mapping view.">
      <p align="center"><sub><strong>Standalone Modal Editor for Inactive Scenes (970×642)</strong><br>Edit Spotify or any inactive profile in isolation without polluting the live mapping page</sub></p>
    </td>
  </tr>
  <tr>
    <td width="50%" valign="top">
      <img src="./assets/readme/screenshots/voice-studio-dark.png" width="100%" alt="Voice Studio showing real-time audio chain, bundled BlackHole 2ch v0.7.1 status, and 4 auto-probed voice tools.">
      <p align="center"><sub><strong>Voice Studio &amp; Audio Chain Monitor</strong><br>Bundled official BlackHole 2ch v0.7.1 installer and automatic hotkey probing for 4 voice tools</sub></p>
    </td>
    <td width="50%" valign="top">
      <img src="./assets/readme/screenshots/general-permissions-dark.png" width="100%" alt="General Settings showing hardware passport, default-on Dockless menu bar residency, and live 4-permission status card.">
      <p align="center"><sub><strong>General Settings · Passport &amp; Live 4-Permission Card</strong><br>Default-on Dockless mode with orphan-proof menu bar lock and one-click permission review</sub></p>
    </td>
  </tr>
</table>

### Dark Obsidian Menu Bar & Four Directional-Motion System Overlays

<table>
  <tr>
    <td width="50%" valign="top">
      <img src="./assets/readme/screenshots/menubar-obsidian-dark.png" width="100%" alt="Dark obsidian Liquid Glass menu bar panel (324pt) with remote thumbnail, live battery, active scene shortcut, and voice mode switch.">
      <p align="center"><sub><strong>Dark Obsidian Liquid Glass Menu Bar (324pt)</strong><br>Real remote artwork, live battery, standalone Active Scene jump row, and quick voice toggle</sub></p>
    </td>
    <td width="50%" valign="top">
      <img src="./assets/readme/screenshots/overlay-window-picker-dark.png" width="100%" alt="Window Switcher overlay pre-selecting the previous window with animated blue focus ring and one-time Screen Recording reminder.">
      <p align="center"><sub><strong>Window Switcher (All Spaces &amp; Minimized)</strong><br>Pre-selects the previous window; native structure cards silently upgrade via ScreenCaptureKit</sub></p>
    </td>
  </tr>
  <tr>
    <td width="50%" valign="top">
      <img src="./assets/readme/screenshots/overlay-control-island-dark.png" width="100%" alt="App Control Mode top Dynamic Island with 4-key cheat strip, bottom-right floating badge, and dark bottom HintBar.">
      <p align="center"><sub><strong>App Control Mode Dynamic Island Trio</strong><br>Top 4-key cheat island, click-through corner badge, and dark bottom HintBar</sub></p>
    </td>
    <td width="50%" valign="top">
      <img src="./assets/readme/screenshots/overlay-system-menu-hold-dark.png" width="100%" alt="System Function Menu with 3×3 SF Symbols grid and 3.0s upward crimson danger-hold confirmation fill.">
      <p align="center"><sub><strong>System Function Menu (3.0s Upward Danger-Hold)</strong><br>Quit App, Lock Screen, and Display Sleep require a continuous 3.0s hold to fill and execute</sub></p>
    </td>
  </tr>
</table>

<p align="center">
  <img src="./assets/readme/screenshots/overlay-app-wheel-dark.png" width="76%" alt="8-node floating Liquid Glass orbit App Wheel with no rectangular backdrop, shortest-arc indicator, and 172px frosted lens.">
  <br>
  <sub><strong>8-Node Floating Liquid Glass App Wheel</strong> · Pure circular ring with shortest-arc continuous rotation and a 172px frosted center lens</sub>
</p>

---

<a id="03-installation"></a>
<p align="center">
  <img src="./assets/brand-e/readme/en/section-03.svg" width="100%" alt="03 Installation: pair remote, install or build AgentController, grant macOS permissions, and optionally install BlackHole 2ch.">
</p>

<p align="center">
  <img src="./assets/brand-e/readme/en/install-path.svg" width="100%" alt="Installation workflow from Bluetooth pairing through app signing, TCC permissions, and optional BlackHole 2ch audio setup.">
</p>

### Requirements

- **macOS**: macOS 14.0 (Sonoma) or later (native macOS 26/27 Liquid Glass with automatic high-contrast fallback on older releases or when Reduce Transparency is enabled)
- **Hardware**: Xiaomi Bluetooth Remote 2 Pro (`RC003-MS`), Xiaomi Bluetooth Remote 2 (`RC001-MS`), Chromecast Voice Remote (`G9N9N`), or Google TV Streamer Remote (`GY3LE`); other standard HID Consumer remotes fall back to a generic profile
- **Build Toolchain**: Apple Silicon (`arm64`) macOS with Xcode (Swift 6 SDK &amp; `SwiftUIMacros` plugin) — zero external package managers needed

### Option A: Download Prebuilt Release (Recommended)

1. Download the latest `AgentController-1.2.1.zip` or `.dmg` from [GitHub Releases](https://github.com/FlameMida/AgentController/releases) and drag `AgentController.app` into `/Applications`.
2. Pair your Bluetooth remote in **System Settings → Bluetooth** (Xiaomi: hold `Home + Back` for ~3s; Google: hold `Back + Home`).
3. Launch `AgentController` and grant **Bluetooth**, **Input Monitoring**, and **Accessibility** permissions during onboarding (revisit or re-authorize anytime in **General → System Permissions &amp; Authorization**).
4. If you want remote microphone voice input, install the bundled official Apple-notarized **BlackHole 2ch v0.7.1** driver with one click from onboarding or the **Voice** page.

### Option B: Build & Sign from Source

> **Why run `scripts/setup-signing.sh` first?**
> macOS TCC permissions (Accessibility &amp; Input Monitoring) anchor to the app's code-signing Designated Requirement. Signing with a fixed local certificate (`AgentController Dev`) preserves TCC grants across rebuilds; `scripts/package.sh` refuses to fall back to ad-hoc signing.

```bash
# 1. Clone the repository
git clone https://github.com/FlameMida/AgentController.git
cd AgentController

# 2. Debug build and full built-in self-test suite (do not use swift build)
./build.sh
.build/AgentController --self-test

# 3. One-time creation of the fixed "AgentController Dev" signing certificate
./scripts/setup-signing.sh

# 4. Build, sign, and lint dist/AgentController.app
./scripts/package.sh
./scripts/package-lint.sh

# 5. Install and launch
cp -R dist/AgentController.app /Applications/
open /Applications/AgentController.app
```

<details>
<summary>Useful development CLI flags (UI preview / diagnostics / snapshots)</summary>

```bash
.build/AgentController --ui-preview                                   # Open GUI preview without Bluetooth/HID capture
.build/AgentController --doctor                                       # Print full environment diagnostics
.build/AgentController --self-test mapping                            # Run a single self-test suite
.build/AgentController --snapshot /tmp/snaps --snapshot-preset readme # Render obsidian-desk README screenshots
```

</details>

---

<a id="04-features--architecture"></a>
<p align="center">
  <img src="./assets/brand-e/readme/en/section-04.svg" width="100%" alt="04 Features and Architecture: isolated BLE HID and ATVV pipelines, auto-follow scenes, and voice studio.">
</p>

### 4.1 Physically Isolated Dual BLE Channels

<p align="center">
  <img src="./assets/brand-e/readme/en/ble-channels.svg" width="100%" alt="Dual BLE channel architecture separating HID key remapping from ATVV 16 kHz IMA ADPCM voice streaming to BlackHole2ch_UID.">
</p>

- **Keys**: BLE HID (`0x07` + `0x0C`) → `hidutil` remapping → `CGEventTap` / Secure Input native protection → `MappingEngine` → frontmost app actions.
- **Voice**: ATVV GATT (`AB5E000x`) → `16 kHz IMA ADPCM` decoding → `AudioBridge` → `BlackHole 2ch v0.7.1` → voice input tool. `AudioBridge` strictly binds to `BlackHole2ch_UID` and immediately halts forwarding if unavailable — never falling back to Mac speakers.

### 4.2 Auto-Follow Scenes & Independent Voice Studio

<p align="center">
  <img src="./assets/brand-e/readme/en/scene-voice-map.svg" width="100%" alt="Scene and voice map showing 7 AI Agent scenes and 4 music scenes above 4 independent auto-probed voice input tools.">
</p>

| Capability | V1 Implementation Details |
| --- | --- |
| **14 Built-In Smart Scenes** | 7 AI Agents (Claude Code, Codex CLI, Antigravity, Antigravity CLI, Claude Desktop, ChatGPT, Pi Agent), 4 music players (Spotify, YouTube Music, QQ Music, NetEase Cloud Music), Chrome, Feishu, and Global baseline. Detects foreground CLI processes (`claude`, `codex`, etc.) inside terminals automatically. |
| **Three-Slot One-Handed Key Model** | Every key exposes fixed slots for Direct Tap, Long Press, and TV App-Control Mode, using a `6px` warm amber dot strictly for scene overrides. Active scenes support explicit inherited-slot disabling and quick global editing, while inactive scenes edit inside an isolated `970×642` modal sheet without disturbing the live mapping view. |
| **Secure Input Protection** | When password fields or `sudo` activate macOS kernel Secure Input, directional, OK, and volume± keys (plus mute on Google remotes) remain natively usable while other relay and voice keys stay silenced to prevent leakage, showing a non-focus-stealing bottom hint bar of genuinely available keys. |
| **ATVV `MIC_EXTEND` Keep-Alive** | Renews active remote microphone sessions every 10 seconds to prevent 15–30s hardware timeouts, with a 5-minute safety auto-stop. Automatically probes local hotkey preferences for Tencent Chatterfly, Doubao IME, NetEase Bageshuo, and macOS System Dictation. |
| **AI Agent Hooks (`events.sock`)** | Local Unix socket listener supports optional Claude Code Hooks (`~/.claude/settings.json`) for non-intrusive corner approval notifications alongside single-instance window activation. Never modifies external configs silently on launch. |
| **Four Directional-Motion Overlays** | Window Switcher (`matchedGeometryEffect` ring + silent `ScreenCaptureKit` upgrade when Screen Recording is granted), App Control Mode Dynamic Island trio, System Function Menu (`3.0s` upward danger-hold fill with instant cancel on BLE disconnect/sleep), and 8-node floating Liquid Glass App Wheel. |
| **Orphan-Proof Residency & Permissions** | Ships with `LSUIElement=true` (menu-bar-only by default), locks the menu bar item whenever Dock icon is hidden, and exposes a live 4-permission status & one-click re-authorization card in General settings. |

See [Architecture.md](./Architecture.md) and [DESIGN.md](./DESIGN.md) for full subsystem contracts and visual specifications.

---

<a id="05-acknowledgments--licenses"></a>
<p align="center">
  <img src="./assets/brand-e/readme/en/section-05.svg" width="100%" alt="05 Acknowledgments and Licenses: AgentController GPL-3.0, MiRemote MIT, and BlackHole 2ch GPL-3.0.">
</p>

| Project / Component | License | Attribution &amp; Notes |
| --- | --- | --- |
| **AgentController** | [GNU GPL v3.0](./LICENSE) | All source code, 3D asset manifests, packaging scripts, and UI implementations are released under GPL-3.0. |
| **MiRemote** | [MIT License](./THIRD_PARTY_LICENSES.md) | Early architectural foundations and initial BLE HID / ATVV prototypes originated from MiRemote. The full MIT copyright and permission notice is preserved in [THIRD_PARTY_LICENSES.md](./THIRD_PARTY_LICENSES.md). |
| **BlackHole 2ch (`v0.7.1`)** | [GNU GPL v3.0](https://github.com/ExistentialAudio/BlackHole) | Zero-latency macOS virtual audio loopback driver by Existential Audio Inc. AgentController bundles the unmodified, Apple Developer ID signed and notarized `.pkg`, verified via `pkgutil --check-signature` and SHA-256 before packaging and installation. |

> All third-party product names, hardware model identifiers, and brand logos belong to their respective owners and are used solely for hardware identification and app integration.

---

<a id="06-contributing--feedback"></a>
<p align="center">
  <img src="./assets/brand-e/readme/en/section-06.svg" width="100%" alt="06 Contributing and Feedback: GitHub Issues, Pull Requests, and Security Advisories.">
</p>

Contributions are welcome — from new Bluetooth remote definitions (`.usdz` models, 2D artwork, keymaps) to AI Agent scene presets, voice tool hotkey probers, and bug fixes:

- **Bug Reports &amp; Feature Requests**: Open an issue on [GitHub Issues](https://github.com/FlameMida/AgentController/issues) with your macOS version, remote model, and the output of `.build/AgentController --doctor`.
- **Pull Requests**: Read [CONTRIBUTING.md](./CONTRIBUTING.md) and [CODE_OF_CONDUCT.md](./CODE_OF_CONDUCT.md). Verify `./build.sh && .build/AgentController --self-test`, `bash -n scripts/*.sh`, and `bash scripts/check-readme-assets.sh` pass before opening a PR.
- **Security Reports**: Do not disclose unpatched vulnerabilities publicly; follow the private reporting instructions in [SECURITY.md](./SECURITY.md).
