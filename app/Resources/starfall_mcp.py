"""Session-scoped local tools for interactive Claude Code. No provider credentials."""
import asyncio
import json
import time

from freefall.server import socket_path
from mcp.server.fastmcp import FastMCP
from mcp.types import ImageContent, TextContent

mcp = FastMCP("Starfall")
last = None


async def request(op, **data):
    async with asyncio.timeout(40):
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
    frame = await request("starfall_observe")
    last = (time.monotonic(), frame.pop("session"), [frame["width"], frame["height"]])
    image = frame.pop("jpeg")
    return [TextContent(type="text", text=json.dumps(frame)), ImageContent(type="image", data=image, mimeType="image/jpeg")]


@mcp.tool()
async def act(command: str) -> list[str]:
    """One background action after observe. JPEG pixels: click X Y, double X Y, scroll X Y DX DY, press cmd+l, type "text". Verify with observe."""
    global last
    prior, last = last, None
    if not prior or time.monotonic() - prior[0] > 30:
        raise ValueError("Observe again first")
    if (not command or len(command) > 2048 or len(command.splitlines()) != 1
            or command.partition(" ")[0] not in {"click", "double", "scroll", "press", "type"}):
        raise ValueError("Unsupported action")
    return await request("starfall_act", session=prior[1], size=prior[2], lines=[command])


if __name__ == "__main__":
    mcp.run(transport="stdio")
