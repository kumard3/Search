#!/usr/bin/env python3
"""Agent tab sleep, wake and capacity in a hidden probe. Run after ./build.sh."""

import subprocess
import sys
import time
from pathlib import Path

import agent_control as ac

sv = ac.sv
sv.use("agent-sleep")


def connect(clients, name, flags=(), sees_tabs=False):
    client = ac.Client(name, flags=flags)
    clients.append(client)
    request = client.send("tools/call", {"name": "list_tabs", "arguments": {}})
    assert ac.until(lambda: ac.agents().get("state") == "asking")
    ac.agents("allow", tabs=sees_tabs)
    out, err = ac.said("list_tabs", {}, client.answer(request))
    assert not err, out
    return client


def open_tab(client, name, path="form"):
    out, err = client.tool("open_tab", url=f"{ac.BASE}/{path}?{name}", look=False)
    assert not err and out.get("page"), out
    return out


def tabs(window=1):
    return {row["url"]: row for row in sv.cmd({"do": "tabs", "window": window})["tabs"]}


def awake_count(opened, rows):
    return sum(not rows[tab["url"]]["asleep"] for tab in opened)


def rss(pid):
    out = subprocess.run(["ps", "-o", "rss=", "-p", str(pid)], capture_output=True, text=True)
    return int(out.stdout.strip() or 0) / 1024


def main():
    t = sv.T()
    clients = []
    try:
        sv.setup(agents=True, spaces=True, **{"tabs.sleep": False})
        sv.launch()
        assert ac.until(lambda: Path(sv.SUPPORT, "Agent", "agent.sock").exists())
        first = sv.cmd({"do": "space"})["current"]
        sv.cmd({"do": "space", "action": "new", "name": "Other"})
        sv.cmd({"do": "space", "action": "go", "index": 1})
        assert ac.until(lambda: sv.cmd({"do": "space"})["current"] == first)
        bench = f"{ac.BASE}/bench"
        sv.cmd({"do": "open", "url": bench})
        a = connect(clients, "Claude Code")
        idle = open_tab(a, "idle", path="memory")
        since = time.monotonic()
        active = open_tab(a, "active")
        before = tabs()[idle["url"]]
        pid = before["process"]
        assert pid > 0, before
        resident = rss(pid)

        time.sleep(max(0, since + 110 - time.monotonic()))
        read, err = a.tool("read_page", page=active["page"])
        t.ok("the agent can use a different tab before the idle deadline", not err, read)
        time.sleep(max(0, since + 115 - time.monotonic()))
        t.ok("an agent tab is still awake before 120 seconds", not tabs()[idle["url"]]["asleep"])
        t.ok("the idle tab sleeps while the bench and recently used tabs stay awake",
             ac.until(lambda: tabs()[idle["url"]]["asleep"], within=20)
             and not tabs()[bench]["asleep"] and not tabs()[active["url"]]["asleep"], tabs())
        dropped = ac.until(lambda: rss(pid) < resident - 8, within=40)
        t.ok(f"the idle WebContent process RSS dropped ({resident:.1f} → {rss(pid):.1f} MiB)",
             dropped and tabs()[idle["url"]]["process"] == 0)

        b = connect(clients, "Codex", sees_tabs=True)
        listed, err = b.tool("list_tabs")
        t.ok("another session cannot see the sleeping tab",
             not err and all(row["url"] != idle["url"] for row in listed["tabs"]), listed)
        read, err = a.tool("read_page", page=idle["page"])
        t.ok("the owner's next read wakes the same page and reads its form",
             not err and read["url"] == idle["url"] and ac.node(read, "textbox", "Name")
             and not tabs()[idle["url"]]["asleep"], read)
        for tab in (idle, active):
            out, err = a.tool("close_tab", page=tab["page"])
            assert not err, out

        own = [open_tab(a, f"a{i}") for i in range(5)]
        out, err = a.tool("read_page", page=own[0]["page"])
        assert not err, out
        own.append(open_tab(a, "a5"))
        rows = tabs()
        t.ok("opening a sixth tab sleeps the session's least recently used tab",
             awake_count(own, rows) == 5 and rows[own[1]["url"]]["asleep"], rows)
        out, err = a.tool("press", page=own[1]["page"], key="Tab")
        rows = tabs()
        t.ok("waking a tab keeps the session at five live tabs and sleeps the next oldest",
             not err and awake_count(own, rows) == 5 and rows[own[2]["url"]]["asleep"], (out, rows))

        other = [open_tab(b, f"b{i}") for i in range(5)]
        c = connect(clients, "Other space", flags=["--space", "Other"])
        third = [open_tab(c, f"c{i}") for i in range(3)]
        target = next(w["n"] for w in sv.cmd({"do": "windows"})["windows"] if w["space"] == "Other")
        rows, elsewhere = tabs(), tabs(target)
        total = awake_count(own + other, rows) + awake_count(third, elsewhere)
        t.ok("the thirteenth tab sleeps the globally oldest live tab across spaces",
             total == 12 and rows[own[3]["url"]]["asleep"], (total, rows, elsewhere))

        a.close()
        assert ac.until(lambda: len(ac.agents()["sessions"]) == 2)
        listed, err = b.tool("list_tabs")
        orphan = next(row["page"] for row in listed["tabs"] if row["url"] == own[3]["url"])
        out, err = b.tool("read_page", page=orphan)
        t.ok("read permission does not let another session wake an unowned tab",
             err and ac.code(out) == "asleep" and tabs()[own[3]["url"]]["asleep"], out)
    finally:
        for client in clients:
            client.close()
        sv.finish()
        t.done()
    sys.exit(1 if t.failed else 0)


if __name__ == "__main__":
    main()
