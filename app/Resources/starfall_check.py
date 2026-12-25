"""Claude Code hook: may Claude's own computer use act for this terminal now?

Starfall does not carry out those actions, so its stop cannot refuse them.
Exit 0 only while this terminal holds a live widget request; exit 2 blocks the
tool, also when Starfall cannot be reached. Standard library only: it runs
before every action.
"""
import json
import os
import socket
import sys
from pathlib import Path


def active(listener):
    with socket.socket(socket.AF_UNIX) as s:
        s.settimeout(5)
        s.connect(str(Path.home() / ".freefall/control-8765.sock"))
        s.sendall(json.dumps(dict(op="widget_active", listener=listener)).encode() + b"\n")
        with s.makefile() as reply:
            return json.loads(reply.readline())["value"]["active"] is True


if __name__ == "__main__":
    try:
        ok = active(os.environ["STARFALL_LISTENER"])
    except Exception:
        ok = False
    if not ok:
        print("Stopped or expired Starfall request. Do not retry; call widget_next.", file=sys.stderr)
        sys.exit(2)
