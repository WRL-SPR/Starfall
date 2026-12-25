"""Session-scoped local tools for interactive Claude Code. No provider credentials."""

import asyncio
import json
import time
import os

from freefall.server import socket_path
from mcp.server.fastmcp import FastMCP
from mcp.types import ImageContent, TextContent

mcp = FastMCP("Starfall")
last = None
# Set when Starfall itself runs Claude Code without a window for one request
# (server/claude_code.py): `act` then takes several steps and returns the new
# screen, which saves a model turn for each.
headless = os.environ.get("STARFALL_WIDGET_ID")
VERBS = {"click", "double", "scroll", "press", "type", "open"}
ACT_S = 120  # Starfall may first wait for the user's answer, up to 60 s, and twice for a risky action


async def request(op, **data):
    async with asyncio.timeout(ACT_S if op in ("starfall_act", "starfall_steps", "starfall_observe") else 40):
        reader, writer = await asyncio.open_unix_connection(socket_path(8765), limit=16 << 20)
        try:
            writer.write(json.dumps(dict(op=op, **data)).encode() + b"\n")
            await writer.drain()
            response = json.loads(await reader.readline())
        finally:
            writer.close()
            await writer.wait_closed()
    if "value" not in response:
        raise ValueError(response.get("error", "Open Starfall first"))
    return response["value"]


def owned():
    """The field that ties a call to its widget request; none in a session opened by hand."""
    return dict(widget_id=headless) if headless else {}


def shown(frame):
    """A frame as tool output, remembered for the next action's pixels."""
    global last
    image = frame.pop("jpeg", None)
    if image is None:  # the actions ended without a new screen
        return [TextContent(type="text", text=json.dumps(frame, ensure_ascii=False))]
    last = (time.monotonic(), frame.pop("session"), [frame["width"], frame["height"]])
    controls = [*filter(None, [frame.pop("shortcuts", None)]), *(frame.pop("controls", None) or [])]
    return [
        TextContent(type="text", text="\n".join([json.dumps(frame, ensure_ascii=False), *controls])),
        ImageContent(type="image", data=image, mimeType="image/jpeg"),
    ]


@mcp.tool()
async def status() -> dict:
    """Check local connection and background mode without taking a screenshot."""
    state = await request("starfall_status")
    state.pop("session", None)
    return state


@mcp.tool()
async def observe():
    """Share a new Starfall screen image with Claude for an authorized desktop task."""
    global last
    last = None
    return shown(await request("starfall_observe", **owned()))


async def act(command: str) -> list[str]:
    """One background action after observe. JPEG pixels: click X Y, double X Y, scroll X Y DX DY, press cmd+l, type "text", open "App name". Verify with observe."""
    global last
    prior, last = last, None
    if not prior or time.monotonic() - prior[0] > 30:
        raise ValueError("Observe again first")
    if not command or len(command) > 2048 or len(command.splitlines()) != 1 or command.partition(" ")[0] not in VERBS:
        raise ValueError("Unsupported action")
    try:
        return await request("starfall_act", session=prior[1], size=prior[2], lines=[command])
    except TimeoutError:
        raise ValueError("No reply from Starfall. The action may still have run: observe before trying again") from None


async def act_and_look(commands: str) -> list:
    """Background actions, one per line, run in order; returns the new screen, so no observe is needed after it.
    click #N, double #N: control N of the newest list; use these whenever the control is listed. type "text", press cmd+l: go to the focused field.
    click X Y, double X Y, scroll X Y DX DY: JPEG pixels of the newest image. Put every step you can already place in one call.
    open "App name", open "https://...": first in its call, and allowed before any image. Only press and type may follow it, such as open "Notes", press cmd+n, type "...". A link opens in the default browser; open "https://..." in "Safari" uses the browser named.
    open "System Settings > PAGE" goes straight to a settings page: Wi-Fi, Bluetooth, Network, Battery, Accessibility, Appearance, Control Center, Desktop & Dock, Displays, Siri, Spotlight, Wallpaper, Notifications, Sound, Focus, Screen Time, Lock Screen, Privacy & Security, Touch ID, Users & Groups, Keyboard, Mouse, Trackpad, Printers, Software Update, Storage, About, Date & Time, Language & Region, Login Items, Sharing, Time Machine, AirDrop."""
    global last
    prior, last = last, None
    lines = [line.strip() for line in commands.splitlines() if line.strip()]
    verbs = [line.partition(" ")[0] for line in lines]
    if not lines or len(lines) > 20 or len(commands) > 4096 or not set(verbs) <= VERBS:
        raise ValueError("Unsupported action")
    if "open" in verbs[1:] or verbs[0] == "open" and not set(verbs[1:]) <= {"press", "type"}:
        raise ValueError("open comes first in its call, and only press and type may follow it")
    if verbs[0] != "open" and (not prior or time.monotonic() - prior[0] > 60):
        raise ValueError("Observe again first")
    try:
        done = await request(
            "starfall_steps", session=prior and prior[1], size=prior and prior[2], lines=lines, **owned()
        )
    except TimeoutError:
        raise ValueError(
            "No reply from Starfall. The actions may still have run: observe before trying again"
        ) from None
    return shown(done)


if headless:
    mcp.tool(name="act")(act_and_look)
else:
    mcp.tool()(act)


if __name__ == "__main__":
    mcp.run(transport="stdio")
