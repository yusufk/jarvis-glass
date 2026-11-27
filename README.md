# JarvisGlass

A native macOS 26 (Tahoe) desktop HUD inspired by a calm J.A.R.V.I.S. avionics glass interface, built with **Swift 6**, **SwiftUI**, and **AppKit** (zero Electron or web views).

JarvisGlass floats over your live macOS desktop as an ultra-translucent optical glass pane, gives you real-time system telemetry and visibility into AI harness frameworks (`kiro` and `kiro-crew`), and lets the embedded chat or external agents **add, modify, resize, and remove native SwiftUI panels on the fly** without restarting.

![JarvisGlass HUD Preview](assets/hud-preview.png)

## Highlights

- **Native macOS 26 Liquid Glass + macOS 15 Fallback**
  - Borderless floating `NSPanel` backed by `NSGlassEffectView` on macOS 26 (Tahoe) and a sibling `NSVisualEffectView` backdrop on macOS 15 so desktop content refracts cleanly behind razor-sharp foreground typography.
  - Uses a **single** root `GlassEffectContainer` with `.glassEffect()`, `.glassEffectID(_:in:)`, and `.interactive()` to preserve 120Hz ProMotion performance.
  - Three live glass presets (`Optical Pane`, `Frosted Glass`, `Deep Tinted`) plus full support for macOS **Reduce Transparency** (high-contrast dark slate fallback) and **Reduce Motion**.
- **Calm Avionics HUD Aesthetic**
  - 45° chamfered glass panels, 1px specular hairline rims, hover-snapping L-shaped corner brackets, a slowly rotating concentric radial core, discrete segmented meters, and tick rulers.
  - Single-hue cool cyan discipline — amber and red appear strictly for threshold/warning alerts.
- **Dynamic On-The-Fly UI Engine (Zero Restart)**
  - Declarative `HUDWidget` + `HUDMutation` JSON engine supporting built-in panels (`TEL.01` System Telemetry, `CTX.02` Harness Ops, `TRN.03` Live Transcript) and dynamically generated panels (`metricGauge`, `checklist`, `keyValue`, `statusBanner`, and composable `customPanel` blocks).
  - Live `DispatchSource` watcher on `~/.jarvis-glass/hud-layout.json` and a local Unix domain socket at `/tmp/jarvis-glass.sock`.
- **Live `kiro` & `kiro-crew` Harness Bridge + Source-Aware Hot-Reload**
  - Auto-discovers local Git / `.kiro` / `.kiro-crew` projects in `~/Development` (or `JARVIS_PROJECTS_ROOT`).
  - Streams CLI stdout/stderr live into the HUD and intercepts `JARVIS_HUD:` directives for autonomous agent UI updates.
  - Maintains `~/.jarvis-glass/session-context.md` with the full Swift source index and live widget JSON, and supports `rebuild` to compile Swift edits and hot-swap the running binary while preserving your layout.

## Requirements

- macOS 15+ (full Liquid Glass features activate automatically on macOS 26 Tahoe)
- Swift 6 / Xcode 26+

## Installation

### Option 1: Homebrew Cask (Recommended)

Install the Universal (`arm64` + `x86_64`) `JarvisGlass.app` directly from this GitHub repository's Cask and Release:

```bash
brew tap yusufk/jarvis-glass https://github.com/yusufk/jarvis-glass
brew install --cask jarvis-glass
```

### Option 2: GitHub Releases

1. Download `JarvisGlass-v0.1.0-macos-universal.zip` from [GitHub Releases](https://github.com/yusufk/jarvis-glass/releases/latest).
2. Unzip and drag `JarvisGlass.app` into `/Applications`.
3. Since the release is ad-hoc signed, right-click → **Open** on first launch (or run `xattr -dr com.apple.quarantine /Applications/JarvisGlass.app`).

### Option 3: Build from Source (Swift Package Manager)

```bash
git clone https://github.com/yusufk/jarvis-glass.git
cd jarvis-glass
swift run JarvisGlass
```

Or open `Package.swift` directly in Xcode 26 and press **⌘R**.

### Menu Bar & Shortcuts

JarvisGlass runs as a lightweight floating HUD accessory with a menu bar item (`aqi.medium`):
- **⇧⌘H** — Show / Hide HUD
- **⇧⌘D** — Expand Dashboard / Collapse to Command Pill
- **Glass Surface** — Switch between `Optical Pane`, `Frosted Glass`, and `Deep Tinted`

## Dynamic Chat & IPC Commands

Type directly into the `TRN.03 // LIVE TRANSCRIPT` command bar, or pipe any command into the local Unix socket `/tmp/jarvis-glass.sock`:

```bash
# Add / update / resize / remove panels without restarting
add metric GPU Load 64%
set gpu-load 88
add checklist Deploy: build, verify, ship
add kv Cluster: nodes=4, region=us-west, mode=auto
add status Build Alert: 2 specs need review warning
rename telemetry to CORE METRICS
resize ops wide
remove telemetry
reset layout

# Switch optical glass translucency live
glass pane
glass frosted
glass tinted

# Sync full source context or hot-rebuild after editing Swift files
context
rebuild
```

### External Agent / Script IPC Example

```bash
echo 'add metric GPU Load 72%' | nc -U /tmp/jarvis-glass.sock
```

Or edit `~/.jarvis-glass/hud-layout.json` directly — changes hot-reload into the live HUD immediately.

## Project Structure

```text
jarvis-glass/
├── Package.swift
├── assets/
│   └── hud-preview.png
└── Sources/JarvisGlass/
    ├── App/
    │   ├── JarvisGlassApp.swift          # @main MenuBarExtra + accessory lifecycle
    │   └── WindowManager.swift           # Floating HUDPanel + NSGlassEffectView / backdrop host
    ├── Theme/
    │   └── JarvisGlassTheme.swift        # ChamferedRect, CornerBrackets, RadialCore, Glass presets
    ├── Models/
    │   ├── HUDWidgetModels.swift         # Codable HUDWidget, HUDBlock, and HUDMutation schema
    │   ├── HarnessModels.swift           # kiro / kiro-crew project, action, and transcript models
    │   └── TelemetrySnapshot.swift       # Live CPU, RAM, and network throughput snapshot
    ├── Services/
    │   ├── SystemTelemetryMonitor.swift  # Mach/BSD live CPU, RAM, and network sampler
    │   ├── HUDLayoutStore.swift          # Observable dynamic layout engine + chat/JSON parser
    │   ├── HarnessBridge.swift           # Unix socket IPC, async CLI runner, workspace scanner
    │   ├── EmbeddedSessionContext.swift  # Source context pack, layout file watcher, self-reload
    │   └── HarnessStore.swift            # Central coordinator for harness ops & HUD mutations
    └── Views/
        ├── HUDView.swift                 # Single GlassEffectContainer + dynamic widget canvas
        ├── CommandPillView.swift         # Bottom-center Voice Orb / Command Pill
        └── Cards/
            ├── SystemTelemetryCard.swift # TEL.01: Radial CPU, sparkline, segmented RAM, Net I/O
            ├── ActiveContextCard.swift   # CTX.02: Scrollable kiro/kiro-crew workspaces + quick actions
            ├── LiveTranscriptCard.swift  # TRN.03: Live feed + command bar
            └── DynamicWidgetCard.swift   # Dynamic renderer for gauges, checklists, KV, banners, custom panels
```

## License

MIT
