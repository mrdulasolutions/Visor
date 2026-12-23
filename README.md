<div align="center">

<img src="docs/screenshots/visor-icon.png" alt="Visor icon" width="112" />

# Visor

**A calm, local-first helmet HUD & SDK for hands-free AI control on macOS.**

Lock targets with a subtle head turn. Approve with a slow blink. Abort with a head shake.  
Zero external hardware. Zero cloud calls. Zero dependencies.

[![Platform](https://img.shields.io/badge/macOS-14%2B%20(Apple%20Silicon)-111827?style=flat-square&logo=apple&logoColor=white)](https://developer.apple.com/macos/)
[![Swift](https://img.shields.io/badge/Swift-5.10%2B-111827?style=flat-square&logo=swift&logoColor=2dd4a3)](https://swift.org)
[![License](https://img.shields.io/badge/License-Apache%202.0-2dd4a3?style=flat-square)](LICENSE)
[![Privacy](https://img.shields.io/badge/Privacy-100%25%20On--Device-38bdf8?style=flat-square)](SECURITY.md)
[![MCP](https://img.shields.io/badge/MCP-Ready-f5a623?style=flat-square)](mcp/visor_mcp.py)

<br />

<img src="docs/screenshots/hero-flight-deck.png" alt="Visor Flight Deck showing a locked approval card" width="920" />

</div>

---

## Why Visor?

Voice breaks down in public and struggles with visual targeting. Raw RGB webcam iris tracking jitters over tiny 12-pixel eye boxes. **Visor takes the fighter-jet / *Earth Afire* helmet approach instead:** smooth, roll-corrected **head orientation** aims the reticle, **deliberate blinks** fire commands, and your **passive facial state** acts as an automatic safety catch.

Everything runs **100% locally** on your MacBook's built-in camera using Apple Vision (`VNDetectFaceLandmarksRequestRevision3`), a One-Euro stabilized Ridge Regression calibrator, and procedural spatial acoustics (`AVAudioEngine`).

---

## The 3-Primitive Grammar (+ Safety Dial)

| Signal | Physical Cue | What It Does |
| :--- | :--- | :--- |
| **1. Lock *(Where)*** | Gentle chin turn (~240 ms dwell) | Magnetically locks corner brackets onto a semantic zone with Schmitt-trigger hysteresis (no border flicker) |
| **2. Commit *(Go)*** | Slow blink (~0.30 s) or double-blink | Approves the locked action; natural involuntary blinks (`< 240 ms`) are ignored |
| **3. Override *(No)*** | Quick head shake, sharp look-away, or eyes closed (> 0.85 s) | Instantly pauses or aborts before execution |
| **4. Friction *(Safety)*** | Passive brow furrow, squint, gaze darting, or lean-in | Transitions `Calm` → `Unsure` (auto-slows + safe-locks high-risk actions) → `Stop` (auto-pause) |

```mermaid
flowchart LR
    A["AI Proposes Action"] --> B["Turn Chin → Target Lock"]
    B --> C{"Passive Friction Dial"}
    C -- "Calm" --> D["Slow / 2× Blink → Approve"]
    C -- "Unsure" --> E["Auto-Slow & Safe-Lock"]
    C -- "Stop / Shake" --> F["Pause / Abort"]
```

---

## Screenshots

<table>
  <tr>
    <td width="50%">
      <img src="docs/screenshots/inspector-safe-lock.png" alt="Visor Inspector drawer with Amber safe-lock active" />
      <p align="center"><sub><b>Inspector &amp; Safe-Lock</b> — Live 2×2 quadrant compass, blink sensitivity tuning, friction dial, spatial earcon preview, and event activity stream.</sub></p>
    </td>
    <td width="50%">
      <img src="docs/screenshots/calibration-flow.png" alt="Visor 4-dot guided calibration" />
      <p align="center"><sub><b>5-Second Setup</b> — Guided 4-dot calibration learns your exact camera angle, scale, and axis sign, then persists across launches.</sub></p>
    </td>
  </tr>
</table>

---

## Calm Spatial Acoustics

No harsh beeps or sci-fi clichés. `VisorKit.SoundFX` synthesizes warm, low-mid (`140–587 Hz`) stereo earcons in real time using `AVAudioEngine`, paired with Trackpad Force Touch haptics and **subtle stereo panning toward the active card**:

- **Lock** — ~58 ms velvet magnetic detent tick
- **Commit** — weighted sub-latch + warm resonant fifth bloom (`G4 → D5`)
- **Abort** — cushioned descending muted double-pulse
- **Friction shift** — soft rounded glass harmonic when entering `Unsure` / `Stop`
- **Calibration** — ascending pentatonic progression ending on a serene open-chord resolve

---

## Quick Start

**Requirements:** macOS 14+ (Apple Silicon recommended), Xcode 16+ / Swift 5.10+.

```bash
git clone https://github.com/mrdulasolutions/Visor.git
cd Visor
./Scripts/build_app.sh
open dist/Visor.app
```

1. Click **`Calibrate`** once — turn your chin toward each glowing ring and tap **`Space`** (4 steps, saved automatically across launches).
2. Glide between cards, **slow-blink** to approve, or **shake your head** to abort.
3. Toggle the top-right **Inspector** icon for the compass, wireframe preview, `Easy / Balanced / Strict` blink sensitivity, and audio previews.

### Global Hotkeys *(no Accessibility permission needed)*

| Shortcut | Action |
| :--- | :--- |
| **`⌥ V`** | Toggle Flight Deck from any app |
| **`⌥ Space`** | Pause / resume camera tracking |
| **`⌥ H`** | Toggle floating HUD overlay |

> Optional: enable **Menu Bar → Accessibility Snap** (and **Real Click on Blink**) to snap brackets onto clickable UI elements across other macOS apps.

---

## SDKs & Agent Integration

Visor runs a local authenticated intent bus on **`127.0.0.1:47777`**. On first launch it generates a random bearer token at **`~/.visor/token`** (`0600`). Every official SDK and the MCP server load it automatically.

### Swift (`VisorKit`)
Embed `SignalEngine`, `RidgeCalibrator`, `SoundFX`, or `VisorClient` directly in any macOS app via Swift Package Manager:

```swift
import VisorKit

let visor = VisorClient()
for try await event in visor.eventStream() {
    print(event.summaryLine)
}
```

### Python *(zero dependencies)*
```bash
python3 sdk/python/example_agent.py
```

```python
from visor_sdk import VisorClient

visor = VisorClient()
result = visor.request_approval(
    title="Deploy to Production",
    subtitle="18 tests passing · +12 / -4 lines",
    destructive=True,
)
print("Approved:" if result["approved"] else "Aborted:", result)
```

### TypeScript *(zero dependencies)*
```ts
import { VisorClient } from "./sdk/ts/src/index.js";

const visor = new VisorClient();
for await (const event of visor.stream()) {
  if (event.type === "COMMIT") console.log("Approved:", event.label);
  if (event.type === "ABORT") console.log("Aborted:", event.reason);
}
```

### MCP Server (`mcp/visor_mcp.py`, zero dependencies)
Connect Claude Desktop, Cursor, Codex, or Antigravity so agents can request hands-free blink approvals:

```json
{
  "mcpServers": {
    "visor": {
      "command": "python3",
      "args": ["/path/to/Visor/mcp/visor_mcp.py"]
    }
  }
}
```

Exposed tools: `visor_status`, `visor_push_targets`, `visor_clear_targets`, and `visor_request_approval`.

---

## Integrations

Plug Visor into the tools you already run — full copy-paste recipes live in **[docs/INTEGRATIONS.md](docs/INTEGRATIONS.md)**:

| Tool / Workflow | How It Connects |
| :--- | :--- |
| **Claude Desktop, Cursor, Claude Code, Codex, Antigravity** | Zero-dependency stdio MCP server (`mcp/visor_mcp.py`) for hands-free `visor_request_approval` |
| **Computer-Use & Agent Frameworks** *(OpenAI, Anthropic, Gemini, LangGraph)* | Python (`sdk/python/visor_sdk.py`) or TypeScript (`sdk/ts`) client reacting to `COMMIT`, `ABORT`, and `FRICTION` |
| **Terminal Scripts, CI & Local Hooks** | Authenticated `curl` against `http://127.0.0.1:47777` with `~/.visor/token` |
| **Raycast, Alfred & Apple Shortcuts** | One-line shell call to `/status` or `/targets` (plus global hotkeys `⌥V`, `⌥Space`, `⌥H`) |
| **Safari, Chrome, Slack, Xcode & Native Mac Apps** | Optional **Menu Bar → Accessibility Snap** + **Real Click on Blink** (`kAXPressAction`) |
| **Custom Swift / macOS Apps** | Embed `VisorKit` directly via Swift Package Manager |

---

## Repository Structure

```text
Visor/
├── Package.swift                # VisorKit library + Visor macOS app
├── Sources/
│   ├── VisorKit/                # Public headless SDK (Models, SignalEngine, RidgeCalibrator, SoundFX, VisorClient)
│   └── Visor/                   # Native macOS app (Vision Rev3 tracker, glass UI, HUD overlay, hotkeys, auth server)
├── sdk/
│   ├── python/                  # Zero-dependency Python SDK + runnable demo
│   └── ts/                      # Zero-dependency TypeScript SDK
├── mcp/visor_mcp.py             # Zero-dependency stdio MCP server
├── Scripts/                     # build_app.sh, make_icon.swift, render_screenshots.swift
├── Tests/selftest.swift         # Core engine & calibration verification suite
└── docs/screenshots/            # Retina showcase renders & app icon
```

---

## Privacy & Security

- **100% on-device:** video frames are processed in memory via Apple Vision and immediately discarded.
- **Authenticated localhost bus:** `/status`, `/events`, and `/targets` require `~/.visor/token` (`0600`) verified in constant time; wildcard browser CORS is disabled.
- See [SECURITY.md](SECURITY.md) for full details.

---

## License

Licensed under the **Apache License 2.0** — see [LICENSE](LICENSE) and [NOTICE](NOTICE).

Copyright 2026 **Carolina SI / AI**, a DBA of **MR Dula Enterprises LLC**.
