#!/usr/bin/env python3
"""Check that wheel ticks pass through the space swipe handler."""
import json
import os
import sys
import time
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import split_view as sv  # noqa: E402

sv.use("space-wheel")
t = sv.T()
IDS = [sv.FIRST_SPACE.upper()] + [f"5E4C0000-0000-4000-8000-0000000000D{k}" for k in range(1, 5)]
NAMES = ["One", "Two", "Three", "Four", "Five"]


def where():
    st = sv.cmd({"do": "space"})
    return NAMES.index(st["current"])


def notches(**f):
    r = sv.cmd({"do": "spacenotch", **f})
    time.sleep(0.6)
    return r


try:
    sv.setup(sidebar=True, spaces=True)
    os.makedirs(sv.SUPPORT, exist_ok=True)
    json.dump([{"id": x, "name": n, "colour": 0, "sharesSignIns": True} for x, n in zip(IDS, NAMES)],
              open(f"{sv.SUPPORT}/spaces.json", "w"))
    for k in range(len(IDS)):
        f = "session.json" if k == 0 else f"session-{IDS[k]}.json"
        tabs = [{"url": f"{sv.BASE}/s{k}-{i}", "title": f"s{k} {i}"} for i in range(3)]
        json.dump({"tabs": tabs, "active": 0}, open(f"{sv.SUPPORT}/{f}", "w"))
    sv.launch()
    sv.cmd({"do": "resize", "width": 1100, "height": 820, "steps": 1})
    time.sleep(1.5)
    t.ok("starts on the first space", where() == 0, where())

    for events in [
        {"dx": 1},
        {"dx": -1},
        {"dx": 3, "count": 2, "every": 0.12},
        {"dy": -3, "dx": 0},
        {"dx": 1, "count": 6, "every": 0.008, "points": 6},
        {"dx": -1, "count": 6, "every": 0.008, "points": 6},
    ]:
        result = notches(**events)
        t.ok(f"{events}: reaches the scroller without switching spaces",
             not result["taken"] and where() == 0 and not result["making"], result)
finally:
    t.done()
    sv.finish()
