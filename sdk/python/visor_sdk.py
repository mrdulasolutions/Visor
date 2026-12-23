"""Zero-dependency Python SDK for the local Visor intent runtime."""

from __future__ import annotations

import json
import os
import time
import urllib.error
import urllib.parse
import urllib.request
from pathlib import Path
from typing import Any, Callable, Dict, Iterator, List, Optional


def load_local_token(token_path: Optional[str] = None) -> Optional[str]:
    """Read Visor's local bearer token from ~/.visor/token if present."""
    path = Path(token_path) if token_path else Path.home() / ".visor" / "token"
    try:
        token = path.read_text(encoding="utf-8").strip()
        return token or None
    except OSError:
        return None


class VisorClient:
    """Client for subscribing to Visor gaze/blink/friction intent events and pushing targets."""

    def __init__(
        self,
        host: str = "127.0.0.1",
        port: int = 47777,
        token: Optional[str] = None,
    ) -> None:
        self.base_url = f"http://{host}:{port}"
        self.token = token if token is not None else (os.environ.get("VISOR_TOKEN") or load_local_token())

    def _headers(self, extra: Optional[Dict[str, str]] = None) -> Dict[str, str]:
        headers: Dict[str, str] = {}
        if self.token:
            headers["Authorization"] = f"Bearer {self.token}"
        if extra:
            headers.update(extra)
        return headers

    def status(self, timeout: float = 5.0) -> Dict[str, Any]:
        req = urllib.request.Request(f"{self.base_url}/status", headers=self._headers())
        with urllib.request.urlopen(req, timeout=timeout) as resp:
            return json.loads(resp.read().decode("utf-8"))

    def push_targets(self, targets: List[Dict[str, Any]], timeout: float = 5.0) -> Dict[str, Any]:
        body = json.dumps(targets).encode("utf-8")
        req = urllib.request.Request(
            f"{self.base_url}/targets",
            data=body,
            method="POST",
            headers=self._headers({"Content-Type": "application/json"}),
        )
        with urllib.request.urlopen(req, timeout=timeout) as resp:
            return json.loads(resp.read().decode("utf-8"))

    def clear_targets(self, timeout: float = 5.0) -> Dict[str, Any]:
        req = urllib.request.Request(
            f"{self.base_url}/targets",
            method="DELETE",
            headers=self._headers(),
        )
        with urllib.request.urlopen(req, timeout=timeout) as resp:
            return json.loads(resp.read().decode("utf-8"))

    def stream(self, timeout: Optional[float] = None) -> Iterator[Dict[str, Any]]:
        """Yield parsed VisorEvent dictionaries from the live SSE intent stream."""
        req = urllib.request.Request(
            f"{self.base_url}/events",
            headers=self._headers({"Accept": "text/event-stream"}),
        )
        with urllib.request.urlopen(req, timeout=timeout) as resp:
            for raw_line in resp:
                line = raw_line.decode("utf-8", errors="ignore").strip()
                if not line.startswith("data: "):
                    continue
                payload = line[6:].strip()
                if payload:
                    try:
                        yield json.loads(payload)
                    except json.JSONDecodeError:
                        continue

    def request_approval(
        self,
        title: str,
        subtitle: str = "",
        destructive: bool = False,
        target_id: Optional[str] = None,
        bounds: Optional[Dict[str, float]] = None,
        timeout_seconds: float = 20.0,
        on_event: Optional[Callable[[Dict[str, Any]], None]] = None,
    ) -> Dict[str, Any]:
        """Push an approval target to Visor and wait until user blinks (COMMIT) or aborts (ABORT)."""
        tid = target_id or f"approval-{int(time.time() * 1000)}"
        rect = bounds or {"x": 520, "y": 300, "width": 360, "height": 180}
        self.push_targets(
            [
                {
                    "id": tid,
                    "title": title,
                    "subtitle": subtitle,
                    "kind": "approval",
                    "destructive": destructive,
                    "bounds": rect,
                    "source": "external",
                }
            ]
        )
        deadline = time.time() + timeout_seconds
        try:
            for event in self.stream(timeout=timeout_seconds):
                if on_event:
                    on_event(event)
                etype = event.get("type")
                if etype == "COMMIT" and event.get("targetId") == tid:
                    return {"approved": True, "event": event}
                if etype == "ABORT" and (event.get("targetId") in (tid, None)):
                    return {"approved": False, "event": event}
                if time.time() >= deadline:
                    return {"approved": False, "reason": "timeout"}
        except urllib.error.URLError as exc:
            return {"approved": False, "reason": str(exc)}
        except TimeoutError:
            return {"approved": False, "reason": "timeout"}
        finally:
            try:
                self.clear_targets()
            except OSError:
                pass
        return {"approved": False, "reason": "stream_closed"}
