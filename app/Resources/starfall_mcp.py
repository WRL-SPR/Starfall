"""Session-scoped local tools for interactive Claude Code. No provider credentials."""
import asyncio
import json
import time
import os
import uuid

from freefall.server import socket_path
from mcp.server.fastmcp import Context, FastMCP
from mcp.types import ImageContent, TextContent

mcp = FastMCP("Starfall")
last = None
# Set when the widget opened this terminal: the request it was opened for. The
# terminal then stays and takes later requests, each with its own ticket, so a
# late answer or action for an earlier one is refused by the app.
first_ticket = os.environ.get("STARFALL_WIDGET_ID")
# Set when Starfall itself runs Claude Code without a window for one request
# (server/claude_code.py): Claude's last words are the answer, so there is no
# widget_next or widget_answer, and `act` takes several steps and returns the
# new screen, which saves a model turn for each.
headless = first_ticket if os.environ.get("STARFALL_HEADLESS") else None
widget = bool(first_ticket)
listener = os.environ.get("STARFALL_LISTENER") or uuid.uuid4().hex  # the launcher shares it with starfall_check.py
NEXT_WAIT_S = 8 * 3600  # an unused terminal stops waiting after this
RETRY_S = 2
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


def owned(ticket):
    """The fields that tie a call to one widget request; none in a session opened by hand."""
    return dict(widget_id=headless or ticket, listener=listener) if widget else {}


def shown(frame, ticket):
    """A frame as tool output, remembered for the next action's pixels."""
    global last
    image = frame.pop("jpeg", None)
    if image is None:  # the actions ended without a new screen
        return [TextContent(type="text", text=json.dumps(frame, ensure_ascii=False))]
    last = (time.monotonic(), frame.pop("session"), [frame["width"], frame["height"]], ticket)
    controls = [*filter(None, [frame.pop("shortcuts", None)]), *(frame.pop("controls", None) or [])]
    return [TextContent(type="text", text="\n".join([json.dumps(frame, ensure_ascii=False), *controls])),
            ImageContent(type="image", data=image, mimeType="image/jpeg")]


@mcp.tool()
async def status() -> dict:
    """Check local connection and background mode without taking a screenshot."""
    state = await request("starfall_status")
    state.pop("session", None)
    return state


@mcp.tool()
async def observe(ticket: str = ""):
    """Share a new Starfall screen image with Claude for an authorized desktop task. ticket: from widget_next, if it gave one."""
    global last
    last = None
    return shown(await request("starfall_observe", **owned(ticket)), ticket)


async def act(command: str, ticket: str = "") -> list[str]:
    """One background action after observe. JPEG pixels: click X Y, double X Y, scroll X Y DX DY, press cmd+l, type "text", open "App name". Verify with observe. ticket: the same as for observe."""
    global last
    prior, last = last, None
    if not prior or prior[3] != ticket or time.monotonic() - prior[0] > 30:
        raise ValueError("Observe again first")
    if (not command or len(command) > 2048 or len(command.splitlines()) != 1
            or command.partition(" ")[0] not in VERBS):
        raise ValueError("Unsupported action")
    try:
        return await request("starfall_act", session=prior[1], size=prior[2], lines=[command], **owned(ticket))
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
        done = await request("starfall_steps", session=prior and prior[1], size=prior and prior[2], lines=lines, **owned(""))
    except TimeoutError:
        raise ValueError("No reply from Starfall. The actions may still have run: observe before trying again") from None
    return shown(done, "")


if headless:
    mcp.tool(name="act")(act_and_look)
else:
    mcp.tool()(act)


async def next_request(progress):
    """The next widget request as (ticket, text), or None after NEXT_WAIT_S."""
    global first_ticket
    ticket, first_ticket = first_ticket, None
    end = time.monotonic() + NEXT_WAIT_S
    while True:
        if ticket:
            try:
                return ticket, await request("widget_input", **owned(ticket))
            except ValueError:
                ticket = None  # stopped, expired or given to another terminal: wait for the next
            except OSError:
                pass  # not reached: this request may still be waiting for us
        if time.monotonic() >= end:
            return None
        # Each round, so Claude Code does not take the quiet wait for a stalled tool.
        await progress()
        if ticket:
            await asyncio.sleep(RETRY_S)
            continue
        try:
            ticket = (await request("widget_wait", listener=listener))["ticket"]
        except (ValueError, OSError):  # Starfall is closed or reconnecting
            ticket = None
            await asyncio.sleep(RETRY_S)


if widget and not headless:
    @mcp.tool()
    async def widget_next(ctx: Context) -> str:
        """Wait for the next user request from the Starfall widget; may block for hours. Returns its ticket and text. No screen access."""
        global last
        last = None
        rounds = 0

        async def progress():
            nonlocal rounds
            rounds += 1
            await ctx.report_progress(rounds, message="Starfall 위젯의 다음 요청을 기다리는 중")

        item = await next_request(progress)
        if item is None:
            return "No request for a long time. Stop here and do not call widget_next again."
        return json.dumps(dict(ticket=item[0], request=item[1]), ensure_ascii=False)

    @mcp.tool()
    async def widget_answer(answer: str, ticket: str) -> str:
        """Return the final answer or failure summary to the widget, ending the request with this ticket."""
        global last
        last = None
        await request("widget_answer", answer=answer, **owned(ticket))
        return "Delivered. Call widget_next to wait for the next request."


if __name__ == "__main__":
    mcp.run(transport="stdio")
