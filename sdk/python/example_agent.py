#!/usr/bin/env python3
"""Runnable demo: connects to Visor.app, pushes two approval cards, and reacts to blinks/shakes."""

from visor_sdk import VisorClient


def main() -> None:
    visor = VisorClient()
    print("Status:", visor.status())

    visor.push_targets(
        [
            {
                "id": "demo-ship",
                "title": "Ship PR #42",
                "subtitle": "All 18 tests green",
                "kind": "diff",
                "destructive": False,
                "bounds": {"x": 220, "y": 260, "width": 320, "height": 180},
                "source": "external",
            },
            {
                "id": "demo-drop",
                "title": "Delete Old Staging DB",
                "subtitle": "Irreversible action",
                "kind": "command",
                "destructive": True,
                "bounds": {"x": 620, "y": 260, "width": 320, "height": 180},
                "source": "external",
            },
        ]
    )
    print("Pushed 2 targets. Turn your chin to lock one, slow-blink to approve, or shake head to abort.")

    try:
        for event in visor.stream():
            etype = event.get("type")
            if etype == "LOCK":
                print(f"LOCKED   -> {event.get('label')}")
            elif etype == "COMMIT":
                print(f"APPROVED -> {event.get('label')} via {event.get('method')}")
            elif etype == "ABORT":
                print(f"ABORTED  -> {event.get('label') or 'active'} ({event.get('reason')})")
            elif etype == "FRICTION":
                print(f"FRICTION -> {event.get('zone')} ({int((event.get('friction') or 0) * 100)}%)")
    except KeyboardInterrupt:
        visor.clear_targets()
        print("\nCleared targets.")


if __name__ == "__main__":
    main()
