# Integrations Guide

Connect **Visor** to the AI agents, IDEs, scripts, and macOS tools you already use.

All local endpoints run on **`http://127.0.0.1:47777`** and authenticate with the bearer token stored at **`~/.visor/token`** (`0600`). Every official SDK and `mcp/visor_mcp.py` loads this token automatically.

---

## 1. AI Coding Agents & IDEs (via MCP)

Visor ships a zero-dependency stdio MCP server at `mcp/visor_mcp.py` exposing:
- `visor_status` — live tracking, locked target, and friction state
- `visor_push_targets` — draw custom semantic bracket cards on screen
- `visor_clear_targets` — remove external cards
- `visor_request_approval` — block until the user **slow-blinks** (`approved: true`) or **shakes their head** (`approved: false`)

### Claude Desktop
Add to `~/Library/Application Support/Claude/claude_desktop_config.json`:
```json
{
  "mcpServers": {
    "visor": {
      "command": "python3",
      "args": ["/ABSOLUTE/PATH/TO/Visor/mcp/visor_mcp.py"]
    }
  }
}
```

### Cursor
Add to `.cursor/mcp.json` (project) or `~/.cursor/mcp.json` (global):
```json
{
  "mcpServers": {
    "visor": {
      "command": "python3",
      "args": ["/ABSOLUTE/PATH/TO/Visor/mcp/visor_mcp.py"]
    }
  }
}
```

### Claude Code / Codex / Antigravity
Add the same `mcpServers.visor` entry in your client's MCP configuration file, or register it via CLI if your client supports it (e.g. `claude mcp add visor -- python3 /ABSOLUTE/PATH/TO/Visor/mcp/visor_mcp.py`).

**Example prompt to try once connected:**
> *"Before running the database migration, ask me for hands-free approval with Visor and mark it destructive."*

---

## 2. Custom AI & Computer-Use Agents

Use Visor as a **human-in-the-loop safety layer** around any agent framework (OpenAI Agents, Anthropic computer use, Gemini, LangGraph, CrewAI, or your own loop).

### Python (`sdk/python/visor_sdk.py`)
```python
from visor_sdk import VisorClient

visor = VisorClient()

def handle_event(event):
    if event["type"] == "FRICTION" and event["zone"] == "amber":
        print("User looks unsure — slowing agent down...")

decision = visor.request_approval(
    title="Apply Auth Refactor",
    subtitle="auth/session.swift · +18 / -9 lines",
    destructive=False,
    timeout_seconds=20,
    on_event=handle_event,
)

if decision["approved"]:
    run_next_step()
else:
    stop_and_ask()
```

### TypeScript / Node.js (`sdk/ts/src/index.ts`)
```ts
import { VisorClient } from "./sdk/ts/src/index.js";

const visor = new VisorClient();

await visor.pushTargets([
  {
    id: "deploy-1",
    title: "Deploy Preview",
    subtitle: "staging · 14 checks green",
    destructive: false,
    bounds: { x: 420, y: 260, width: 340, height: 180 },
  },
]);

for await (const event of visor.stream()) {
  if (event.type === "COMMIT" && event.targetId === "deploy-1") {
    await triggerDeploy();
    await visor.clearTargets();
    break;
  }
  if (event.type === "ABORT") {
    await visor.clearTargets();
    break;
  }
}
```

---

## 3. Shell Scripts & `curl`

Read the local bearer token from `~/.visor/token`:

```bash
TOKEN=$(cat ~/.visor/token)

# Check live status
curl -s -H "Authorization: Bearer $TOKEN" http://127.0.0.1:47777/status

# Stream real-time intent events (SSE)
curl -N -H "Authorization: Bearer $TOKEN" http://127.0.0.1:47777/events

# Push a custom target card onto the HUD
curl -s -X POST http://127.0.0.1:47777/targets \
  -H "Authorization: Bearer $TOKEN" \
  -H "Content-Type: application/json" \
  -d '[{"id":"cli-1","title":"Run Tests","subtitle":"swift test","kind":"command","destructive":false,"bounds":{"x":500,"y":300,"width":320,"height":160},"source":"external"}]'

# Clear external targets
curl -s -X DELETE -H "Authorization: Bearer $TOKEN" http://127.0.0.1:47777/targets
```

---

## 4. macOS Apps & Launchers

### Raycast / Alfred / Shortcuts
Bind a quick script or Shortcut action to check Visor status or push a temporary approval bracket:
```bash
#!/usr/bin/env bash
TOKEN=$(cat ~/.visor/token)
curl -s -H "Authorization: Bearer $TOKEN" http://127.0.0.1:47777/status | python3 -m json.tool
```

### Real Clicks in Safari, Chrome, Slack, Xcode, etc.
1. Open the **Visor** menu bar icon.
2. Enable **Toggle Accessibility Snap (Other Apps)** and **Toggle Real Click on Blink (Other Apps)**.
3. Grant **Visor** permission in *System Settings → Privacy & Security → Accessibility*.
4. Use **`⌥ V`** to hide the Flight Deck while keeping Visor active over your workspace.

---

## 5. Native macOS / Swift Apps (`VisorKit`)

Add Visor as a Swift Package dependency in your `Package.swift`:

```swift
dependencies: [
    .package(url: "https://github.com/mrdulasolutions/Visor.git", branch: "main")
]
```

Then depend on the `"VisorKit"` library product to use `VisorClient`, `SignalEngine`, `RidgeCalibrator`, `SoundFX`, and all shared models directly in Swift.
