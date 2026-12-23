#!/usr/bin/env python3
"""Zero-dependency stdio MCP server exposing Visor to AI agents (Claude, Codex, Antigravity, Cursor).

Tools:
  - visor_status           : Inspect live face-lock, friction zone, and camera status
  - visor_push_targets     : Display semantic target brackets on the user's screen
  - visor_clear_targets    : Clear external targets
  - visor_request_approval : Push an approval card and block until slow-blink (approve) or head-shake (abort)
"""

from __future__ import annotations

import json
import sys
from pathlib import Path
from typing import Any, Dict

# Allow importing sibling sdk/python/visor_sdk.py directly with zero installs.
ROOT = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(ROOT / "sdk" / "python"))

from visor_sdk import VisorClient  # noqa: E402

CLIENT = VisorClient()

TOOLS = [
    {
        "name": "visor_status",
        "description": "Get current Visor tracking state, locked target, and passive friction score.",
        "inputSchema": {"type": "object", "properties": {}, "additionalProperties": False},
    },
    {
        "name": "visor_push_targets",
        "description": "Push custom semantic target cards onto the user's Visor HUD overlay.",
        "inputSchema": {
            "type": "object",
            "properties": {
                "targets": {
                    "type": "array",
                    "items": {
                        "type": "object",
                        "properties": {
                            "id": {"type": "string"},
                            "title": {"type": "string"},
                            "subtitle": {"type": "string"},
                            "destructive": {"type": "boolean"},
                            "bounds": {
                                "type": "object",
                                "properties": {
                                    "x": {"type": "number"},
                                    "y": {"type": "number"},
                                    "width": {"type": "number"},
                                    "height": {"type": "number"},
                                },
                                "required": ["x", "y", "width", "height"],
                            },
                        },
                        "required": ["id", "title", "bounds"],
                    },
                }
            },
            "required": ["targets"],
        },
    },
    {
        "name": "visor_clear_targets",
        "description": "Clear any external targets previously pushed to Visor.",
        "inputSchema": {"type": "object", "properties": {}, "additionalProperties": False},
    },
    {
        "name": "visor_request_approval",
        "description": "Ask the human for hands-free approval via Visor: slow-blink approves, head-shake aborts.",
        "inputSchema": {
            "type": "object",
            "properties": {
                "title": {"type": "string"},
                "subtitle": {"type": "string"},
                "destructive": {"type": "boolean"},
                "timeout_seconds": {"type": "number", "default": 20},
            },
            "required": ["title"],
        },
    },
]


def _reply(msg_id: Any, result: Dict[str, Any]) -> None:
    sys.stdout.write(json.dumps({"jsonrpc": "2.0", "id": msg_id, "result": result}) + "\n")
    sys.stdout.flush()


def _reply_error(msg_id: Any, code: int, message: str) -> None:
    sys.stdout.write(json.dumps({"jsonrpc": "2.0", "id": msg_id, "error": {"code": code, "message": message}}) + "\n")
    sys.stdout.flush()


def _handle_tool(name: str, args: Dict[str, Any]) -> Dict[str, Any]:
    if name == "visor_status":
        data = CLIENT.status()
    elif name == "visor_push_targets":
        data = CLIENT.push_targets(args["targets"])
    elif name == "visor_clear_targets":
        data = CLIENT.clear_targets()
    elif name == "visor_request_approval":
        data = CLIENT.request_approval(
            title=args["title"],
            subtitle=args.get("subtitle", ""),
            destructive=bool(args.get("destructive", False)),
            timeout_seconds=float(args.get("timeout_seconds", 20.0)),
        )
    else:
        raise ValueError(f"Unknown tool: {name}")
    return {"content": [{"type": "text", "text": json.dumps(data)}]}


def main() -> None:
    for line in sys.stdin:
        line = line.strip()
        if not line:
            continue
        try:
            req = json.loads(line)
        except json.JSONDecodeError:
            continue

        msg_id = req.get("id")
        method = req.get("method")
        params = req.get("params") or {}

        if method == "initialize":
            _reply(
                msg_id,
                {
                    "protocolVersion": "2024-11-05",
                    "serverInfo": {"name": "visor-mcp", "version": "0.2.0"},
                    "capabilities": {"tools": {}},
                },
            )
        elif method == "notifications/initialized":
            continue
        elif method == "tools/list":
            _reply(msg_id, {"tools": TOOLS})
        elif method == "tools/call":
            try:
                _reply(msg_id, _handle_tool(params["name"], params.get("arguments") or {}))
            except Exception as exc:  # noqa: BLE001
                _reply(msg_id, {"isError": True, "content": [{"type": "text", "text": str(exc)}]})
        elif msg_id is not None:
            _reply_error(msg_id, -32601, f"Method not found: {method}")


if __name__ == "__main__":
    main()
